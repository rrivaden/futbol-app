import Foundation
import FutbolCore
/// The `WCSession` operations the phone uses (`Platform/PhoneSessionAdapter`), as plain values.
/// `updateApplicationContext`, `receivedApplicationContext`, `sendMessage` and `sendMessageData`
/// join in task 9.29, with the settings and live receivers that use them.
@MainActor
protocol PhoneSessionLike: AnyObject {
    /// `activationState == .activated`.
    var isActivated: Bool { get }
    var isPaired: Bool { get }
    var isWatchAppInstalled: Bool { get }
    var isReachable: Bool { get }
    func activate()
    func transferUserInfo(_ userInfo: [String: String])
}
/// Everything the one `WCSessionDelegate` receives, copied off the WatchConnectivity queue.
/// Context and messages are for decision 3 C (task 9.29: `SettingsSync`, `LiveClient`); until
/// then they are ignored.
enum WCIncoming: Equatable, Sendable {
    /// `didReceive file`, read inside the callback (`Incoming.read`).
    case file(Incoming)
    /// `didReceiveApplicationContext`, String values only (9.29 changes it to `Data`, D8).
    case applicationContext([String: String])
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
    }
    func watchStateChanged() {
        replies.watchStateChanged()
    }
    func reachabilityChanged() {
        log.d(Self.tag, "reachable \(session.isReachable)")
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
        for ext in extensions where ext(m) { return }
        log.d(Self.tag, "message ignored")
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
