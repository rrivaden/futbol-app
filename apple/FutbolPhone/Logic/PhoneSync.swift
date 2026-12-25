import Foundation
import FutbolCore
/// The `WCSession` operations the phone uses (`Platform/PhoneSessionAdapter`), as plain values.
/// The context and message calls are for decision 3 C (task 9.29, D8): `SettingsSync` and
/// `LiveClient`. The phone never sends message data, so `sendMessageData` is not here.
@MainActor
protocol PhoneSessionLike: AnyObject {
    /// `activationState == .activated`.
    var isActivated: Bool { get }
    var isPaired: Bool { get }
    var isWatchAppInstalled: Bool { get }
    var isReachable: Bool { get }
    func activate()
    func transferUserInfo(_ userInfo: [String: String])
    /// `WCSession.updateApplicationContext`; throws when the session is not activated or the
    /// watch app is not installed (the system's rule), and then nothing was sent.
    func updateApplicationContext(_ context: [String: Any]) throws
    /// The latest context the watch sent (`WCSession.receivedApplicationContext`).
    var receivedApplicationContext: [String: Any] { get }
    /// `sendMessage(message, replyHandler: nil, errorHandler:)`; the adapter logs a failure.
    func sendMessage(_ message: [String: String])
}
/// Everything the one `WCSessionDelegate` receives, copied off the WatchConnectivity queue.
/// Context and message data are for decision 3 C (task 9.29: `SettingsSync`, `LiveClient`).
enum WCIncoming: Equatable, Sendable {
    /// `didReceive file`, read inside the callback (`Incoming.read`).
    case file(Incoming)
    /// `didReceiveApplicationContext`, `Data` values only (D8: `settingsReport` is UTF-8 JSON).
    case applicationContext([String: Data])
    /// `didReceiveMessage`, String values only (unused on the phone).
    case message([String: String])
    /// `didReceiveMessageData` (Live_Status, 9.29).
    case messageData(Data)
}
/// Phone side of Match_Record sync (design "Sync end to end", Requirements 9.3, 9.5): each
/// received file goes through `MatchIntake`; its outcome becomes a reply in `PendingReplies`,
/// which is flushed after each intake, on activation completion and on every watch state change.
@MainActor
final class PhoneSync {
    static let tag = "PhoneSync"
    private let session: PhoneSessionLike
    private let intake: MatchIntake
    let replies: PendingReplies
    private let log: Logger
    /// Decision 3 C receivers (task 9.29); each returns true when it took the message.
    var extensions: [(WCIncoming) -> Bool] = []
    /// Called when activation completes and on every watch state change, after the replies are
    /// flushed (`SettingsSync.resendPending`, review finding 6).
    var sessionReady: [() -> Void] = []
    init(session: PhoneSessionLike, store: MatchStore, scheduler: Scheduling, log: Logger) {
        self.session = session
        self.log = log
        intake = MatchIntake(store: store, log: log)
        replies = PendingReplies(session: session, scheduler: scheduler, log: log)
    }
    /// Launch: activate the session (the delegate is set by the adapter first).
    func start() {
        session.activate()
    }
    func activationCompleted() {
        replies.flush()
        for f in sessionReady { f() }
    }
    func watchStateChanged() {
        replies.watchStateChanged()
        for f in sessionReady { f() }
    }
    func reachabilityChanged() {
        log.i(Self.tag, "Futbol.Live reachable=\(session.isReachable)")
    }
    /// A finished `transferUserInfo` (the adapter copies the String values and the error).
    func userInfoTransferFinished(_ userInfo: [String: String], error: TransferError?) {
        replies.transferFinished(userInfo, error: error)
    }
    /// The one dispatch point for everything the delegate receives.
    func dispatch(_ m: WCIncoming) {
        if case .file(let item) = m {
            file(item)
            return
        }
        if case .messageData(let bytes) = m { liveRx(bytes) }
        for ext in extensions where ext(m) { return }
        log.d(Self.tag, "message ignored")
    }
    /// Every received Live_Status, before `LiveClient` filters it (open screen, seq order), with the
    /// fixed prefix that `scripts/apple.sh sync-e2e` reads from the phone simulator's log to check
    /// that the watch stops streaming after `close` (task 9.33). `seq` and size only (15.4).
    static let liveRxPrefix = "Futbol.Live rx"
    private func liveRx(_ bytes: Data) {
        switch LiveStatusCodec.decode(bytes) {
        case .ok(let s): log.i(Self.tag, "\(Self.liveRxPrefix) seq=\(s.seq)")
        case .rejected: log.i(Self.tag, "\(Self.liveRxPrefix) rejected size=\(bytes.count)")
        }
    }
    private func file(_ item: Incoming) {
        guard let id = item.id else {
            _ = intake.handle(item)
            return
        }
        switch intake.handle(item) {
        case .ack: replies.enqueue(.ack(id))
        case .reject(let reason): replies.enqueue(.reject(id, reason: reason))
        case .ignore, .retryLater: return
        }
        replies.flush()
    }
}
