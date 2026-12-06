// Spike S7 (throwaway) phone side. Activates WCSession at launch (also when
// iOS launches the app in the background for a transfer) and logs the app
// state changes. On session(_:didReceive file:) it logs entry first, reads the
// file before the call returns (the system deletes it afterwards), checks size
// and SHA-256 against the metadata, moves it into Documents/inbox, and acks
// three ways so the spike shows which one reaches the watch:
// transferUserInfo(["ack": id]) (the design's path), updateApplicationContext
// (["ack": id]) and, if reachable, sendMessage(["ack": id]). The acks wait
// until isPaired && isWatchAppInstalled and are retried after a 7006
// (watchAppNotInstalled) failure (see "acks" below).
// It answers sendMessage pings with a pong and a separate
// transferUserInfo(["probe": ping]) and updateApplicationContext(["pctx":
// ping]), replies to sendMessageData with the data's SHA-256, and logs
// userInfo and application context from the watch.
import SwiftUI
import UIKit
import WatchConnectivity

@main
struct S7PhoneApp: App {
    @StateObject private var spike = PhoneSpike.shared

    init() { PhoneSpike.shared.start() }

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Text("S7 Phone").font(.headline)
                Text(spike.status).font(.footnote).multilineTextAlignment(.center)
            }
        }
    }
}

func appStateName(_ state: UIApplication.State) -> String {
    switch state {
    case .active: return "active"
    case .inactive: return "inactive"
    case .background: return "background"
    @unknown default: return "unknown"
    }
}

final class PhoneSpike: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneSpike()

    @Published var status = "starting"
    private var started = false
    private var activationStartMs: Int64 = 0
    private var observers: [NSObjectProtocol] = []
    private var context: [String: Any] = [:]
    private let contextLock = NSLock()

    /// Merges into the outgoing application context (it replaces the whole
    /// dictionary) and sends it.
    private func updateContext(_ values: [String: Any], _ label: String) {
        contextLock.lock()
        for (k, v) in values { context[k] = v }
        let copy = context
        contextLock.unlock()
        do {
            try WCSession.default.updateApplicationContext(copy)
            Out.result("phone_context_updated", "\(label) ok")
        } catch {
            Out.result("phone_context_updated", "\(label) error=\(short(error))")
        }
    }

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.status = text }
    }

    private func appState() -> String {
        if Thread.isMainThread { return appStateName(UIApplication.shared.applicationState) }
        return DispatchQueue.main.sync { appStateName(UIApplication.shared.applicationState) }
    }

    func start() {
        guard !started else { return }
        started = true
        Out.result("phone_launch", "t=\(nowMs())")
        DispatchQueue.main.async {
            Out.result("phone_app_state_at_launch", appStateName(UIApplication.shared.applicationState))
        }
        let names: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "active"),
            (UIApplication.willResignActiveNotification, "will_resign_active"),
            (UIApplication.didEnterBackgroundNotification, "background"),
            (UIApplication.willEnterForegroundNotification, "will_enter_foreground"),
        ]
        for (name, label) in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Out.result("phone_app_state_changed", "\(label) t=\(nowMs())")
            })
        }
        Out.result("phone_supported", yn(WCSession.isSupported()))
        guard WCSession.isSupported() else { setStatus("WCSession not supported"); return }
        let session = WCSession.default
        session.delegate = self
        activationStartMs = nowMs()
        session.activate()
        setStatus("activating")
    }

    private func logWatchState(_ session: WCSession, _ prefix: String) {
        Out.result("\(prefix)_is_paired", yn(session.isPaired))
        Out.result("\(prefix)_watch_app_installed", yn(session.isWatchAppInstalled))
        Out.result("\(prefix)_is_reachable", yn(session.isReachable))
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        Out.result("phone_activation",
                   "\(activationName(activationState)) error=\(errText(error)) ms=\(nowMs() - activationStartMs)")
        logWatchState(session, "phone")
        Out.result("phone_has_content_pending", yn(session.hasContentPending))
        Out.result("phone_outstanding_userinfo_transfers", "\(session.outstandingUserInfoTransfers.count)")
        let received = session.receivedApplicationContext
        if !received.isEmpty {
            Out.result("phone_context_at_activation", "keys=\(received.keys.sorted().joined(separator: ",")) wctx=\(received["wctx"] as? String ?? "-")")
        }
        Out.result("phone_watch_directory", session.watchDirectoryURL == nil ? "nil" : "set")
        setStatus("activation \(activationName(activationState))")
        ackQueue.async { self.flushAcks(session, trigger: "activation") }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        Out.result("phone_session_inactive", "t=\(nowMs())")
    }

    func sessionDidDeactivate(_ session: WCSession) {
        Out.result("phone_session_deactivated", "t=\(nowMs())")
        session.activate()
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        Out.result("phone_watch_state_changed", "t=\(nowMs())")
        logWatchState(session, "phone_watch_state_changed")
        ackQueue.async { self.flushAcks(session, trigger: "watch_state_changed") }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        Out.result("phone_reachability_changed", "reachable=\(yn(session.isReachable)) content_pending=\(yn(session.hasContentPending)) outstanding_userinfo=\(session.outstandingUserInfoTransfers.count) t=\(nowMs())")
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let received = nowMs()
        let metadata = file.metadata ?? [:]
        let id = metadata["id"] as? String ?? "?"
        Out.result("phone_file_delegate",
                   "enter id=\(id) t=\(received) main=\(yn(Thread.isMainThread)) app_state=\(appState()) exists=\(yn(FileManager.default.fileExists(atPath: file.fileURL.path)))")
        let expectedSize = (metadata["size"] as? NSNumber)?.intValue ?? -1
        let expectedHash = metadata["sha256"] as? String ?? ""
        let sent = (metadata["sentAtMs"] as? NSNumber)?.int64Value ?? 0
        guard let data = try? Data(contentsOf: file.fileURL) else {
            Out.result("phone_file_received", "id=\(id) read=error")
            return
        }
        let hash = sha256Hex(data)
        Out.result("phone_file_received",
                   "id=\(id) size=\(data.count) size_match=\(yn(data.count == expectedSize)) sha256_match=\(yn(hash == expectedHash)) latency_ms=\(sent > 0 ? received - sent : -1)")
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("inbox", isDirectory: true)
        let dest = dir.appendingPathComponent("\(id).bin")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: file.fileURL, to: dest)
            Out.result("phone_file_moved", "id=\(id) ok")
        } catch {
            Out.result("phone_file_moved", "id=\(id) error=\(short(error))")
        }
        queueAck(id, session)
        setStatus("received \(id)")
    }

    // MARK: acks
    // Run 20261202-180441-3c5b92bf: the ack was queued while the phone still
    // saw isWatchAppInstalled=no and failed with WCErrorDomain 7006
    // (watchAppNotInstalled); sessionWatchStateDidChange reported the app
    // installed a moment later. So an ack waits for isPaired &&
    // isWatchAppInstalled (flushed on activation and on every watch state
    // change), and a 7006 failure puts it back in the queue for another try.
    // All ack state lives on ackQueue (delegate callbacks come on other queues).
    private let ackQueue = DispatchQueue(label: "s7.phone.ack")
    private var pendingAcks: [String] = []           // waiting for the watch state
    private var ackAttempts: [String: Int] = [:]     // sent, not yet finished without error
    private let maxAckAttempts = 4

    private func watchReady(_ session: WCSession) -> Bool {
        session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    private func queueAck(_ id: String, _ session: WCSession) {
        ackQueue.async {
            if !self.pendingAcks.contains(id) { self.pendingAcks.append(id) }
            self.flushAcks(session, trigger: "file")
        }
    }

    /// On ackQueue: sends the queued acks if the watch app is installed, else logs the deferral.
    private func flushAcks(_ session: WCSession, trigger: String) {
        guard !pendingAcks.isEmpty else { return }
        guard watchReady(session) else {
            Out.result("phone_ack_deferred",
                       "ids=\(pendingAcks.joined(separator: ",")) trigger=\(trigger) activated=\(yn(session.activationState == .activated)) is_paired=\(yn(session.isPaired)) watch_app_installed=\(yn(session.isWatchAppInstalled)) t=\(nowMs())")
            return
        }
        let ids = pendingAcks
        pendingAcks.removeAll()
        for id in ids { sendAck(id, session, trigger: trigger) }
    }

    /// On ackQueue: the three ack paths (transferUserInfo, application context, sendMessage if reachable).
    private func sendAck(_ id: String, _ session: WCSession, trigger: String) {
        let attempt = (ackAttempts[id] ?? 0) + 1
        ackAttempts[id] = attempt
        let transfer = session.transferUserInfo(["ack": id])
        Out.result("phone_ack_queued",
                   "id=\(id) attempt=\(attempt) trigger=\(trigger) transferring=\(yn(transfer.isTransferring)) outstanding=\(session.outstandingUserInfoTransfers.count) reachable=\(yn(session.isReachable)) watch_app_installed=\(yn(session.isWatchAppInstalled))")
        updateContext(["ack": id, "t": NSNumber(value: nowMs())], "ack=\(id) attempt=\(attempt)")
        if session.isReachable {
            session.sendMessage(["ack": id], replyHandler: nil) { error in
                Out.result("phone_message_ack", "id=\(id) attempt=\(attempt) error=\(short(error))")
            }
            Out.result("phone_message_ack", "id=\(id) attempt=\(attempt) sent")
        } else {
            Out.result("phone_message_ack", "id=\(id) attempt=\(attempt) skipped reachable=no")
        }
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let info = userInfoTransfer.userInfo
        let ackId = info["ack"] as? String
        let probeId = info["probe"] as? String
        let kind = ackId != nil ? "ack" : (probeId != nil ? "probe" : "unknown")
        Out.result("phone_userinfo_finished",
                   "\(kind)=\(ackId ?? probeId ?? "?") error=\(errText(error)) t=\(nowMs())")
        let nsError = error as NSError?
        let notInstalled = nsError?.domain == WCErrorDomain
            && nsError?.code == WCError.Code.watchAppNotInstalled.rawValue
        ackQueue.async {
            if let ackId = ackId, error == nil {
                self.ackAttempts[ackId] = nil
                Out.result("phone_ack_delivered", "id=\(ackId) t=\(nowMs())")
                return
            }
            guard notInstalled else { return }
            // In run 20261202-180441 the failed transfer's userInfo was empty
            // ("probe=?"), so with no id every ack not yet finished is retried
            // (a duplicate ack on the watch is harmless).
            let candidates = ackId.map { [$0] } ?? Array(self.ackAttempts.keys)
            var retry: [String] = []
            for id in candidates where !self.pendingAcks.contains(id) {
                if (self.ackAttempts[id] ?? 0) < self.maxAckAttempts {
                    self.pendingAcks.append(id)
                    retry.append(id)
                } else {
                    Out.result("phone_ack_gave_up", "id=\(id) attempts=\(self.ackAttempts[id] ?? 0)")
                }
            }
            guard !retry.isEmpty else { return }
            let ready = self.watchReady(session)
            Out.result("phone_ack_retry",
                       "ids=\(retry.joined(separator: ",")) reason=7006 watch_ready=\(yn(ready)) t=\(nowMs())")
            // If the watch state already changed (the 7006 arrived after
            // sessionWatchStateDidChange), retry after 2 s; otherwise the next
            // watch state change flushes the queue.
            if ready {
                self.ackQueue.asyncAfter(deadline: .now() + 2) { self.flushAcks(session, trigger: "retry_7006") }
            }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let id = userInfo["wprobe"] as? String ?? "?"
        let sent = (userInfo["sentAtMs"] as? NSNumber)?.int64Value ?? 0
        Out.result("phone_userinfo_received",
                   "wprobe=\(id) latency_ms=\(sent > 0 ? nowMs() - sent : -1) app_state=\(appState())")
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        let ping = message["ping"] as? String ?? "?"
        Out.result("phone_message_received", "ping=\(ping) app_state=\(appState())")
        replyHandler(["pong": ping])
        let transfer = session.transferUserInfo(["probe": ping])
        Out.result("phone_probe_queued", "probe=\(ping) transferring=\(yn(transfer.isTransferring)) outstanding=\(session.outstandingUserInfoTransfers.count)")
        updateContext(["pctx": ping], "pctx=\(ping)")
    }

    func session(_ session: WCSession, didReceiveMessageData messageData: Data,
                 replyHandler: @escaping (Data) -> Void) {
        let hash = sha256Hex(messageData)
        Out.result("phone_data_received", "size=\(messageData.count) t=\(nowMs())")
        replyHandler(Data(hash.utf8))
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Out.result("phone_context_received",
                   "wctx=\(applicationContext["wctx"] as? String ?? "-") keys=\(applicationContext.keys.sorted().joined(separator: ",")) t=\(nowMs())")
    }
}
