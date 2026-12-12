import Foundation
import WatchConnectivity

/// The Watch_App's only `WCSessionDelegate` (design `WatchSync` row). Delegate callbacks copy
/// their payloads into plain values and post to the main actor, where `WatchSync.dispatch`
/// handles them (and, from task 9.28, the decision 3 C receivers).
@MainActor
final class WCSessionAdapter: NSObject, WCSessionLike, WCSessionDelegate {
    private let session: WCSession? = WCSession.isSupported() ? WCSession.default : nil
    weak var sync: WatchSync?

    var isActivated: Bool { session?.activationState == .activated }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    func outstandingTransferIds() -> Set<String> {
        let ids = (session?.outstandingFileTransfers ?? [])
            .filter(\.isTransferring)
            .compactMap { $0.file.metadata?["id"] as? String }
        return Set(ids)
    }

    func transferFile(_ url: URL, metadata: [String: String]) {
        _ = session?.transferFile(url, metadata: metadata)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.activationCompleted() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let strings = userInfo.compactMapValues { $0 as? String }
        let info = SyncUserInfo(strings: strings, hasOtherValues: strings.count != userInfo.count)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.dispatch(.userInfo(info)) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let strings = applicationContext.compactMapValues { $0 as? String }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.dispatch(.applicationContext(strings)) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.dispatch(.message(messageData)) }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let id = fileTransfer.file.metadata?["id"] as? String
        let msg = error.map { String(describing: $0) }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.transferFinished(id: id, error: msg) }
        }
    }
}
