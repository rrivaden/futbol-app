import Foundation
import FutbolCore

/// iOS_Companion side of Settings_Push (phase 9 plan 9.29, D6, D8; Requirement 18). Port of
/// Android `settings/SettingsSync.kt`.
///
/// - `edit`: merges the edit into the pending push (`seq` = edit epoch ms, strictly increasing),
///   writes `settings-push.json` atomically, then sends `updateApplicationContext(["settingsPush":
///   data])` (UTF-8 JSON `Data`, at most 1024 bytes). A Half Length edit that would leave the ET
///   Length above it also pushes the capped ET Length (the `SettingsModel.setHalfLength` rule).
/// - `resendPending`: sends the stored push again (at launch, when activation completes and on
///   every watch state change), because a context that failed to send does not exist.
/// - `onReport`: decodes the watch's report, stores it as `settings-report.json` and completes
///   the pending push once `appliedSeq` covers it (file deleted, empty context sent).
/// - `refresh`: the watch's `receivedApplicationContext["settingsReport"]`, when present, wins
///   over the stored report whatever its `appliedSeq` (D6); the file is only the fallback.
///
/// Shown values: the `SettingsModel` defaults, then the report's values, then the pending push
/// on top; ET Length at most Half Length. Main actor only.
@MainActor
final class SettingsSync {
    static let tag = "SettingsSync"
    static let dirName = "settings"
    static let pushFile = "settings-push.json"
    static let reportFile = "settings-report.json"

    /// The `SettingsModel` defaults for every report key.
    nonisolated static let defaults: [String: Stored?] = [
        SettingsModel.keyHalfLen: .int(Int32(SettingsModel.defaultHalfLen)),
        SettingsModel.keyNumPeriods: .int(Int32(SettingsModel.defaultNumPeriods)),
        SettingsModel.keyEtLen: .int(Int32(SettingsModel.defaultEtLen)),
        SettingsModel.keyKnockout: .bool(SettingsModel.defaultKnockout),
        SettingsModel.keyClockDown: .bool(SettingsModel.defaultClockDown),
        SettingsModel.keyPosition: .int(Int32(SettingsModel.defaultPosition)),
        SettingsModel.keyScoreOn: .bool(SettingsModel.defaultScoreOn),
        SettingsModel.keyMaxHr: .none,
    ]

    struct State: Equatable {
        /// Every report key; `maxHr` may hold nil (Off).
        let values: [String: Stored?]
        let pending: SettingsPush?
        let report: SettingsReport?
        let reachable: Bool
        /// "Watch not connected": no report has ever arrived and the watch is not reachable. On
        /// iOS `isReachable` is false whenever the watch app is not running, so a known report
        /// is shown without the banner (Android shows it whenever no node is reachable).
        var notConnected: Bool { report == nil && !reachable }
    }

    private let store: StoreIo
    private let session: PhoneSessionLike
    private let time: TimeSource
    private let log: Logger
    private var loaded = false
    private var pending: SettingsPush?
    private var report: SettingsReport?
    private var observers: [@MainActor () -> Void] = []

    init(store: StoreIo, session: PhoneSessionLike, time: TimeSource, log: Logger) {
        self.store = store
        self.session = session
        self.time = time
        self.log = log
    }

    /// `f` runs after every accepted report and every edit.
    func observe(_ f: @escaping @MainActor () -> Void) { observers.append(f) }

    func state() -> State {
        load()
        return snapshot()
    }

    /// Reads the watch's latest context; its report, when present, wins over the stored one.
    func refresh() -> State {
        load()
        if let bytes = session.receivedApplicationContext[PhoneContract.settingsReport] as? Data {
            return onReport(bytes)
        }
        return snapshot()
    }

    /// `PhoneSync` extension: takes every application context. A context without the report key
    /// (the watch has not reported yet) changes nothing.
    func handle(_ m: WCIncoming) -> Bool {
        guard case .applicationContext(let ctx) = m else { return false }
        if let bytes = ctx[PhoneContract.settingsReport] { _ = onReport(bytes) }
        return true
    }

    /// A report from the context; an invalid one is ignored with a W log naming the rule.
    @discardableResult
    func onReport(_ bytes: Data) -> State {
        load()
        switch SettingsPushCodec.decodeReport(bytes, log) {
        case .rejected(let rule):
            log.w(Self.tag, "report ignored: \(rule)")
        case .ok(let r):
            report = r
            write(Self.reportFile, bytes)
            let before = pending
            pending = SettingsPushMerge.afterReport(pending, r.appliedSeq)
            if before != nil && pending == nil {
                store.delete(Self.pushFile)
                send([:], what: "empty context")
                log.i(Self.tag, "push completed: seq \(r.appliedSeq)")
            }
            notify()
        }
        return snapshot()
    }

    /// False when `value` is not valid for `key` (nothing changes).
    @discardableResult
    func edit(_ key: String, _ value: Stored?) -> Bool {
        load()
        let shown = shownValues()
        let half = Self.int(shown, SettingsModel.keyHalfLen)
        let ok: Bool
        switch key {
        case SettingsModel.keyHalfLen: ok = SettingsModel.validHalfLength(value)
        case SettingsModel.keyEtLen: ok = SettingsModel.validEtLength(value, half)
        case SettingsModel.keyPosition: ok = SettingsModel.validPosition(value)
        case SettingsModel.keyMaxHr: ok = SettingsModel.validMaxHr(value)
        case SettingsModel.keyKnockout, SettingsModel.keyClockDown, SettingsModel.keyScoreOn: ok = value?.boolValue != nil
        default: ok = false
        }
        if !ok {
            log.w(Self.tag, "edit ignored: \(key)")
            return false
        }
        let now = time.epochMs()
        var p = SettingsPushMerge.merge(pending, SettingsPushMerge.Edit(key, value, now))
        if key == SettingsModel.keyHalfLen, let v = value?.intValue, Self.int(shown, SettingsModel.keyEtLen) > v {
            p = SettingsPushMerge.merge(p, SettingsPushMerge.Edit(SettingsModel.keyEtLen, value, now))
        }
        // seq strictly increases, so the watch never takes a later edit for an applied one.
        if let prev = pending, p.seq <= prev.seq { p = SettingsPush(prev.seq + 1, p.values) }
        let bytes = SettingsPushCodec.encodePush(p)
        if bytes.count > PhoneContract.maxPayloadBytes {
            log.w(Self.tag, "push refused: size \(bytes.count)")
            return false
        }
        write(Self.pushFile, bytes)
        pending = p
        _ = sendPush(bytes)
        notify()
        return true
    }

    /// Sends the stored push again; nothing when no push is pending.
    func resendPending() {
        load()
        guard pending != nil, let bytes = read(Self.pushFile) else { return }
        if sendPush(bytes) { log.d(Self.tag, "push re-sent: seq \(pending?.seq ?? 0)") }
    }

    /// `updateApplicationContext(["settingsPush": bytes])`; refuses more than 1024 bytes.
    func sendPush(_ bytes: Data) -> Bool {
        if bytes.count > PhoneContract.maxPayloadBytes {
            log.w(Self.tag, "push refused: size \(bytes.count)")
            return false
        }
        return send([PhoneContract.settingsPush: bytes], what: "push")
    }

    @discardableResult
    private func send(_ ctx: [String: Any], what: String) -> Bool {
        do {
            try session.updateApplicationContext(ctx)
            return true
        } catch {
            log.w(Self.tag, "\(what) send failed")
            return false
        }
    }

    private func snapshot() -> State {
        State(values: shownValues(), pending: pending, report: report, reachable: session.isReachable)
    }

    private func shownValues() -> [String: Stored?] {
        var v = Self.defaults
        for (k, x) in report?.values ?? [:] { v.updateValue(x, forKey: k) }
        for (k, x) in pending?.values ?? [:] { v.updateValue(x, forKey: k) }
        let half = v[SettingsModel.keyHalfLen].flatMap { $0?.intValue } ?? SettingsModel.defaultHalfLen
        let et = v[SettingsModel.keyEtLen].flatMap { $0?.intValue } ?? SettingsModel.defaultEtLen
        v.updateValue(.int(Int32(half)), forKey: SettingsModel.keyHalfLen)
        v.updateValue(.int(Int32(min(et, half))), forKey: SettingsModel.keyEtLen)
        return v
    }

    nonisolated static func int(_ values: [String: Stored?], _ key: String) -> Int {
        values[key].flatMap { $0?.intValue } ?? 0
    }

    private func notify() {
        for f in observers { f() }
    }

    private func load() {
        if loaded { return }
        loaded = true
        if let b = read(Self.pushFile) {
            switch SettingsPushCodec.decodePush(b, log) {
            case .ok(let p): pending = p
            case .rejected(let rule): log.w(Self.tag, "stored push ignored: \(rule)")
            }
        }
        if let b = read(Self.reportFile) {
            switch SettingsPushCodec.decodeReport(b, log) {
            case .ok(let r): report = r
            case .rejected(let rule): log.w(Self.tag, "stored report ignored: \(rule)")
            }
        }
    }

    private func read(_ name: String) -> Data? {
        do {
            return try store.read(name)
        } catch {
            log.w(Self.tag, "read failed: \(name)")
            return nil
        }
    }

    private func write(_ name: String, _ bytes: Data) {
        do {
            try store.writeAtomic(name, bytes)
        } catch {
            log.w(Self.tag, "write failed: \(name)")
        }
    }
}
