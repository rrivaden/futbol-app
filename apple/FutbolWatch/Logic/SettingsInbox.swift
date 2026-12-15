import Foundation
import FutbolCore

/// The `WCSession` surface of `SettingsInbox` (`Platform/WCSessionAdapter`): the watch's own
/// application context, which carries the report. Throws when the session is not activated.
@MainActor
protocol SettingsSessionLike: AnyObject {
    func updateApplicationContext(_ ctx: [String: Data]) throws
}

/// `settings-pending.json`: `{"appliedSeq": N, "push": <push JSON or null>}`, written atomically
/// (temporary file, rename). A missing or unreadable file reads as nothing pending and
/// `appliedSeq` 0. Port of Android `PendingStore` (task 6.29).
@MainActor
final class SettingsPendingStore {
    static let fileName = "settings-pending.json"
    struct State: Equatable {
        var push: SettingsPush?
        var appliedSeq: Int64
    }

    let url: URL
    private let log: Logger

    init(url: URL, log: Logger) {
        self.url = url
        self.log = log
    }

    func read() -> State {
        guard let data = try? Data(contentsOf: url) else { return State(push: nil, appliedSeq: 0) }
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            log.w(SettingsInbox.tag, "pending file unreadable")
            return State(push: nil, appliedSeq: 0)
        }
        let seq = (o["appliedSeq"] as? NSNumber)?.int64Value ?? 0
        var push: SettingsPush?
        if let p = o["push"], !(p is NSNull),
           let bytes = try? JSONSerialization.data(withJSONObject: p),
           case .ok(let m) = SettingsPushCodec.decodePush(bytes) {
            push = m
        }
        return State(push: push, appliedSeq: seq)
    }

    @discardableResult
    func write(_ s: State) -> Bool {
        var push = "null"
        if let p = s.push { push = String(decoding: SettingsPushCodec.encodePush(p), as: UTF8.self) }
        let text = "{\"appliedSeq\":\(s.appliedSeq),\"push\":\(push)}"
        do {
            try FileIO.atomicWrite(Data(text.utf8), to: url)
            return true
        } catch {
            log.w(SettingsInbox.tag, "pending file not written")
            return false
        }
    }
}

/// Watch side of Settings_Push (design "Settings editing from the phone", watch side;
/// Requirements 18.3 to 18.6). Port of Android `SettingsInbox` (task 6.29) over WatchConnectivity:
///
/// - The phone's push is `Data` (Core codec JSON) under the `settingsPush` application context
///   key, received in `didReceiveApplicationContext` and, at activation, from
///   `receivedApplicationContext` (both reach `handle` through `WatchSync.dispatch`).
/// - The decisions are the Core's `PendingSettings`, persisted in `settings-pending.json`. A push
///   applies only when idle (PreMatch with an empty journal); during a Match it stays pending
///   until `applyPending()` after Save or Discard. A stale push (`seq` not above `appliedSeq`)
///   is ignored; a watch change drops that key from the pending push.
/// - The report goes out with `updateApplicationContext(["settingsReport": data])` after every
///   change, at launch and at activation. Main actor only.
@MainActor
final class SettingsInbox {
    static let tag = "SettingsInbox"
    static let pushKey = "settingsPush"
    static let reportKey = "settingsReport"

    private let store: SettingsPendingStore
    private let session: SettingsSessionLike
    private let settings: SettingsModel
    private let state: () -> MatchState.Id
    private let journalEmpty: () -> Bool
    private let log: Logger
    private let pendingSettings: PendingSettings
    /// Called after a push was applied (the host rebuilds the screen).
    var onApplied: (() -> Void)?

    init(
        store: SettingsPendingStore, session: SettingsSessionLike, settings: SettingsModel,
        state: @escaping () -> MatchState.Id, journalEmpty: @escaping () -> Bool, log: Logger
    ) {
        self.store = store
        self.session = session
        self.settings = settings
        self.state = state
        self.journalEmpty = journalEmpty
        self.log = log
        let s = store.read()
        pendingSettings = PendingSettings(log, pending: s.push, appliedSeq: s.appliedSeq)
    }

    func pending() -> SettingsPush? { pendingSettings.pending() }
    func appliedSeq() -> Int64 { pendingSettings.appliedSeq() }

    /// `WatchSync` extension: takes every application context. A push is handled by `onPush`;
    /// when nothing was applied (no push, stale, or kept pending) the current values are
    /// reported, so a report lost before activation is repeated. A rejected push is not reported.
    func handle(_ m: WCIncoming) -> Bool {
        guard case .applicationContext(let ctx) = m else { return false }
        if let bytes = ctx[Self.pushKey] {
            switch onPush(bytes) {
            case .rejected: return true
            case .applied: return true
            case .stale, .kept: break
            }
        }
        reportNow()
        return true
    }

    enum PushResult: Equatable { case rejected, stale, kept, applied }

    /// A pushed `Data` value.
    @discardableResult
    func onPush(_ bytes: Data) -> PushResult {
        let p: SettingsPush
        switch SettingsPushCodec.decodePush(bytes, log) {
        case .rejected(let rule):
            log.w(Self.tag, "push rejected: \(rule)")
            return .rejected
        case .ok(let m):
            p = m
        }
        if !pendingSettings.onPush(p) {
            log.d(Self.tag, "push ignored: stale seq")
            return .stale
        }
        persist()
        return applyPending() ? .applied : .kept
    }

    /// Applies the pending push when idle, then persists and reports. True when it applied.
    @discardableResult
    func applyPending() -> Bool {
        guard let applied = pendingSettings.apply(settings, state(), journalEmpty: journalEmpty()) else { return false }
        if settings.lastWriteFailed() { log.w(Self.tag, "applied settings not saved") }
        persist()
        send(SettingsPushCodec.encodeReport(applied.report))
        log.i(Self.tag, "push applied, seq \(applied.appliedSeq), ignored \(applied.ignored.count)")
        onApplied?()
        return true
    }

    /// The user changed `key` on the watch: the watch value wins for that key; a report follows.
    func onWatchChange(_ key: String) {
        let before = pendingSettings.pending()
        pendingSettings.onWatchChange(key)
        if pendingSettings.pending() != before { persist() }
        reportNow()
    }

    func reportNow() {
        send(SettingsPushCodec.encodeReport(PendingSettings.report(settings, pendingSettings.appliedSeq())))
    }

    private func persist() {
        store.write(.init(push: pendingSettings.pending(), appliedSeq: pendingSettings.appliedSeq()))
    }

    private func send(_ bytes: Data) {
        do {
            try session.updateApplicationContext([Self.reportKey: bytes])
        } catch {
            log.w(Self.tag, "report not sent")
        }
    }
}
