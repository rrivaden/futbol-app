import Foundation
import WatchConnectivity
import os

/// The Watch_App's only `WCSessionDelegate` (design `WatchSync` row). Delegate callbacks copy
/// their payloads into plain values and post to the main actor, where `WatchSync.dispatch`
/// handles them (and, from task 9.28, the decision 3 C receivers).
@MainActor
final class WCSessionAdapter: NSObject, WCSessionLike, SettingsSessionLike, LiveSessionLike, WCSessionDelegate {
    private let session: WCSession? = WCSession.isSupported() ? WCSession.default : nil
    weak var sync: WatchSync?

    var isActivated: Bool { session?.activationState == .activated }

    func activate() {
        guard let session else { return }
        // Task 9.33: LiveSender's "Futbol.Live" lines, persisted (notice) for sync-e2e.
        let live = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol.watchkitapp", category: LiveSender.tag)
        LiveSender.trace = { msg in live.notice("\(msg, privacy: .public)") }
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

    private struct NoSession: Error {}

    /// Task 9.28: the settings report (`["settingsReport": data]`).
    func updateApplicationContext(_ ctx: [String: Data]) throws {
        guard let session else { throw NoSession() }
        try session.updateApplicationContext(ctx)
    }

    var isReachable: Bool { session?.isReachable ?? false }

    /// Task 9.28: a Live_Status; the error handler runs on a WatchConnectivity queue.
    func sendMessageData(_ data: Data, onError: @escaping @MainActor @Sendable (String) -> Void) {
        guard let session else { return }
        session.sendMessageData(data, replyHandler: nil, errorHandler: { @Sendable error in
            let msg = String(describing: error)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { onError(msg) }
            }
        })
    }

    nonisolated private static func dataValues(_ ctx: [String: Any]) -> [String: Data] {
        ctx.compactMapValues { $0 as? Data }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        // The phone's latest context (a push sent while the app was not running) at activation.
        let ctx = activationState == .activated ? Self.dataValues(session.receivedApplicationContext) : nil
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.sync?.activationCompleted()
                if let ctx { self.sync?.dispatch(.applicationContext(ctx)) }
            }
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
        let values = Self.dataValues(applicationContext)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.dispatch(.applicationContext(values)) }
        }
    }

    /// The phone's live lease, `["live": "open"|"close"]` (sent with no reply handler).
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let strings = message.compactMapValues { $0 as? String }
        // Task 9.33: persisted, so sync-e2e can tell whether the phone's lease reached the watch.
        os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol.watchkitapp", category: "WCSessionAdapter")
            .notice("Futbol.Live didReceiveMessage keys=\(strings.keys.sorted().joined(separator: ","), privacy: .public) live=\(strings["live"] ?? "-", privacy: .public) reachable=\(session.isReachable, privacy: .public)")
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.sync?.dispatch(.messageDict(strings)) }
        }
    }

    /// Task 9.33: reachability changes, logged only (`LiveSender` reads `isReachable` per send).
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol.watchkitapp", category: "WCSessionAdapter")
            .notice("Futbol.Live reachability \(session.isReachable, privacy: .public)")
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
