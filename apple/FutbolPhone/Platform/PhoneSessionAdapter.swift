import Foundation
import WatchConnectivity
/// The iOS_Companion's only `WCSessionDelegate` (phase 9 plan, D4). Delegate callbacks copy their
/// payloads into plain `Sendable` values and post to the main actor, where `PhoneSync` handles
/// them. The received file is read inside `didReceive file` (bounded, `Incoming.read`), because
/// the system deletes it when the callback returns.
@MainActor
final class PhoneSessionAdapter: NSObject, PhoneSessionLike, WCSessionDelegate {
    private let session: WCSession? = WCSession.isSupported() ? WCSession.default : nil
    weak var sync: PhoneSync?
    var log: PhoneLog?
    var isActivated: Bool { session?.activationState == .activated }
    var isPaired: Bool { session?.isPaired ?? false }
    var isWatchAppInstalled: Bool { session?.isWatchAppInstalled ?? false }
    var isReachable: Bool { session?.isReachable ?? false }
    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }
    func transferUserInfo(_ userInfo: [String: String]) {
        _ = session?.transferUserInfo(userInfo)
    }
    func updateApplicationContext(_ context: [String: Any]) throws {
        guard let session else { throw NSError(domain: "WCErrorDomain", code: 7001) }
        try session.updateApplicationContext(context)
    }
    var receivedApplicationContext: [String: Any] { session?.receivedApplicationContext ?? [:] }
    /// Live lease words (D8); a failure is logged with the error code only.
    func sendMessage(_ message: [String: String]) {
        guard let session else { return }
        let log = self.log
        session.sendMessage(message, replyHandler: nil) { e in
            log?.d("PhoneSession", "sendMessage failed: \((e as NSError).code)")
        }
    }
    private nonisolated func post(_ block: @escaping @MainActor @Sendable (PhoneSync) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let sync = self.sync { block(sync) }
            }
        }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        post { $0.activationCompleted() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// After a watch switch the old session deactivates; activate again for the new watch.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        post { $0.watchStateChanged() }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        post { $0.reachabilityChanged() }
    }
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let id = file.metadata?[PhoneContract.fileId] as? String
        let item = Incoming.read(file.fileURL, id: id)
        post { $0.dispatch(.file(item)) }
    }
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let info = userInfoTransfer.userInfo.compactMapValues { $0 as? String }
        let err = error.map { e -> TransferError in
            let ns = e as NSError
            return TransferError(domain: ns.domain, code: ns.code)
        }
        post { $0.userInfoTransferFinished(info, error: err) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext.compactMapValues { $0 as? Data }
        post { $0.dispatch(.applicationContext(data)) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let strings = message.compactMapValues { $0 as? String }
        post { $0.dispatch(.message(strings)) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        post { $0.dispatch(.messageData(messageData)) }
    }
}
