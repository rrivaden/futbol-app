import Foundation
import FutbolCore

/// The `WCSession` operations `WatchSync` uses (`Platform/WCSessionAdapter`), as plain values.
@MainActor
protocol WCSessionLike: AnyObject {
    /// `activationState == .activated`.
    var isActivated: Bool { get }
    func activate()
    /// The `"id"` metadata of every `outstandingFileTransfers` entry still transferring.
    func outstandingTransferIds() -> Set<String>
    func transferFile(_ url: URL, metadata: [String: String])
}

/// A `didReceiveUserInfo` payload copied off the WatchConnectivity queue: the String values,
/// and whether any value was not a String (then the message is invalid).
struct SyncUserInfo: Equatable, Sendable {
    var strings: [String: String]
    var hasOtherValues: Bool

    init(strings: [String: String], hasOtherValues: Bool = false) {
        self.strings = strings
        self.hasOtherValues = hasOtherValues
    }
}

/// Everything the one `WCSessionDelegate` receives. Application context and messages are for
/// decision 3 C (task 9.28): the context (its `Data` values, from `didReceiveApplicationContext`
/// and from `receivedApplicationContext` at activation) goes to `SettingsInbox`, a
/// `didReceiveMessage` dictionary (its String values) to `LiveSender`.
enum WCIncoming: Equatable, Sendable {
    case userInfo(SyncUserInfo)
    case applicationContext([String: Data])
    case message(Data)
    case messageDict([String: String])
}

/// Watch side of Match_Record sync (design `WatchSync` row and "Android identity, signing and
/// sync retry", Watch_App retry rule):
///
/// - While the Outbox holds a `pending` or `sent` record, at launch, on each PreMatch display
///   and when activation completes, every such record with no outstanding
///   `WCSessionFileTransfer` is sent with `transferFile(url, metadata: ["id": id])` and marked
///   `sent`. An empty Outbox sends nothing on any trigger; before activation nothing is sent
///   (activation completion triggers again).
/// - `didReceiveUserInfo`: exactly `["ack": id]`, or exactly `["reject": id, "reason": text]`
///   with a reason of at most 200 characters, for a known Outbox id. Ack deletes the record,
///   reject marks it `rejected`. Anything else is ignored (D).
@MainActor
final class WatchSync {
    static let tag = "WatchSync"
    static let maxReasonLength = 200

    private let session: WCSessionLike
    private let outbox: Outbox
    private let log: Logger
    /// Called after the Outbox changed (the host refreshes "n not synced").
    var onChange: (() -> Void)?
    /// Decision 3 C receivers (task 9.28); each returns true when it took the message.
    var extensions: [(WCIncoming) -> Bool] = []

    init(session: WCSessionLike, outbox: Outbox, log: Logger) {
        self.session = session
        self.outbox = outbox
        self.log = log
    }

    /// Launch: activate the session, then the launch trigger.
    func start() {
        session.activate()
        trigger("launch")
    }

    /// The retry rule; `why` is logged.
    func trigger(_ why: String) {
        MainThread.check()
        let ids = outbox.toSend()
        if ids.isEmpty { return }
        guard session.isActivated else {
            log.d(Self.tag, "\(why): session not activated yet")
            return
        }
        let outstanding = session.outstandingTransferIds()
        var sent = 0
        for id in ids where !outstanding.contains(id) {
            session.transferFile(outbox.fileURL(id), metadata: ["id": id])
            outbox.markSent(id)
            sent += 1
        }
        if sent > 0 {
            log.i(Self.tag, "\(why): \(sent) record(s) sent")
            onChange?()
        }
    }

    func activationCompleted() { trigger("activation") }

    /// A finished `WCSessionFileTransfer`; a failure keeps the record `sent`, so the next
    /// trigger sends it again.
    func transferFinished(id: String?, error: String?) {
        if let error { log.w(Self.tag, "transfer failed: \(error)") }
    }

    /// The one dispatch point for everything the delegate receives.
    func dispatch(_ m: WCIncoming) {
        MainThread.check()
        if case .userInfo(let info) = m {
            userInfo(info)
            return
        }
        for ext in extensions where ext(m) { return }
        log.d(Self.tag, "message ignored")
    }

    private func userInfo(_ info: SyncUserInfo) {
        let keys = Set(info.strings.keys)
        if info.hasOtherValues {
            log.d(Self.tag, "userInfo ignored: value of the wrong type")
            return
        }
        if keys == ["ack"], let id = info.strings["ack"], known(id) {
            if outbox.ack(id) { onChange?() }
            return
        }
        if keys == ["reject", "reason"], let id = info.strings["reject"], let reason = info.strings["reason"],
           reason.count <= Self.maxReasonLength, known(id) {
            log.w(Self.tag, "record rejected by the phone: \(reason)")
            if outbox.markRejected(id) { onChange?() }
            return
        }
        log.d(Self.tag, "userInfo ignored")
    }

    private func known(_ id: String) -> Bool { Outbox.isValidId(id) && outbox.state(id) != nil }
}
