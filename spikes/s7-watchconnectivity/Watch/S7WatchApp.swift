// Spike S7 (throwaway) watch side. Activates WCSession at launch and, with
// -S7Scenario send, writes a 512,000-byte generated file and sends it to the
// phone with transferFile (metadata: id, size, sha256, sentAtMs), plus a small
// transferUserInfo(["wprobe": id]) to test userInfo watch -> phone on its own.
// It sends only once isCompanionAppInstalled is true: if it is false at
// activation it waits up to 30 s for sessionCompanionAppInstalledDidChange,
// else logs watch_send=skipped (run-s7.sh then relaunches the app).
// Logs every way the phone acks: transferUserInfo (watch_ack_received),
// updateApplicationContext (watch_context_received) and sendMessage
// (watch_message_ack_received). With -S7Probe yes (default) it then probes
// sendMessage once (after the ack, or 60 s after sending); the phone answers
// with a pong, a separate transferUserInfo(["probe": tag]) and an
// updateApplicationContext(["pctx": tag]). After the pong the watch sends the
// same 512,000 bytes with sendMessageData (the phone replies with their
// SHA-256); if that is too large, in 64,000-byte chunks (the test fallback).
// The watch also sends updateApplicationContext(["wctx": id]) with the file.
//
// Launch arguments (UserDefaults):
//   -S7Scenario send     send one file after activation (else only activate)
//   -S7Tag <tag>         transfer id suffix and payload seed (default "a")
//   -S7RunId <id>        transfer id prefix
//   -S7Probe yes|no      run the sendMessage probe (default yes)
import SwiftUI
import WatchConnectivity

@main
struct S7WatchApp: App {
    @StateObject private var spike = WatchSpike.shared

    init() { WatchSpike.shared.start() }

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 4) {
                Text("S7 Watch").font(.headline)
                Text(spike.status).font(.footnote).multilineTextAlignment(.center)
            }
        }
    }
}

final class WatchSpike: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSpike()
    static let fileSize = 512_000
    static let companionWaitS = 30

    @Published var status = "starting"
    private var started = false
    private var sent = false
    private var activationStartMs: Int64 = 0
    private var sentAtMs: [String: Int64] = [:]
    private var probed = false
    private let scenario = UserDefaults.standard.string(forKey: "S7Scenario") ?? "none"
    private let tag = UserDefaults.standard.string(forKey: "S7Tag") ?? "a"
    private let runId = UserDefaults.standard.string(forKey: "S7RunId") ?? "s7"
    private let probe = (UserDefaults.standard.string(forKey: "S7Probe") ?? "yes") != "no"

    private func setStatus(_ text: String) {
        DispatchQueue.main.async { self.status = text }
    }

    func start() {
        guard !started else { return }
        started = true
        Out.result("watch_launch", "t=\(nowMs()) scenario=\(scenario) tag=\(tag) probe=\(yn(probe))")
        Out.result("watch_supported", yn(WCSession.isSupported()))
        guard WCSession.isSupported() else { setStatus("WCSession not supported"); return }
        let session = WCSession.default
        session.delegate = self
        activationStartMs = nowMs()
        session.activate()
        setStatus("activating")
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        Out.result("watch_activation",
                   "\(activationName(activationState)) error=\(errText(error)) ms=\(nowMs() - activationStartMs)")
        Out.result("watch_is_reachable", yn(session.isReachable))
        Out.result("watch_companion_installed", yn(session.isCompanionAppInstalled))
        Out.result("watch_has_content_pending", yn(session.hasContentPending))
        Out.result("watch_outstanding_file_transfers", "\(session.outstandingFileTransfers.count)")
        Out.result("watch_outstanding_userinfo_transfers", "\(session.outstandingUserInfoTransfers.count)")
        let context = session.receivedApplicationContext
        if !context.isEmpty {
            Out.result("watch_context_at_activation", "keys=\(context.keys.sorted().joined(separator: ",")) ack=\(context["ack"] as? String ?? "-")")
        }
        setStatus("activation \(activationName(activationState))")
        guard activationState == .activated, scenario == "send" else { return }
        DispatchQueue.main.async { self.sendWhenCompanionInstalled(deadline: nowMs() + Int64(Self.companionWaitS) * 1000) }
    }

    /// Polls isCompanionAppInstalled every second (the change callback also
    /// triggers a send) until the deadline; sends once.
    private func sendWhenCompanionInstalled(deadline: Int64) {
        guard !sent else { return }
        let session = WCSession.default
        if session.isCompanionAppInstalled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.sendFile() }
            return
        }
        if nowMs() >= deadline {
            Out.result("watch_send", "skipped reason=companion_not_installed waited_s=\(Self.companionWaitS)")
            setStatus("companion not installed")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.sendWhenCompanionInstalled(deadline: deadline) }
    }

    private func sendFile() {
        guard !sent else { return }
        sent = true
        let id = "\(runId)-\(tag)"
        let bytes = payload(size: Self.fileSize, tag: id)
        let hash = sha256Hex(bytes)
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("outbox", isDirectory: true)
        let url = dir.appendingPathComponent("\(id).bin")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
        } catch {
            Out.result("watch_file_write", "error=\(short(error))")
            setStatus("write failed")
            return
        }
        let session = WCSession.default
        let t = nowMs()
        sentAtMs[id] = t
        let metadata: [String: Any] = [
            "id": id, "size": bytes.count, "sha256": hash, "sentAtMs": NSNumber(value: t),
        ]
        let transfer = session.transferFile(url, metadata: metadata)
        Out.result("watch_file_sent",
                   "id=\(id) size=\(bytes.count) sha256=\(hash) t=\(t) reachable=\(yn(session.isReachable)) companion=\(yn(session.isCompanionAppInstalled)) transferring=\(yn(transfer.isTransferring))")
        let probeTransfer = session.transferUserInfo(["wprobe": id, "sentAtMs": NSNumber(value: t)])
        Out.result("watch_userinfo_sent", "wprobe=\(id) transferring=\(yn(probeTransfer.isTransferring))")
        do {
            try session.updateApplicationContext(["wctx": id, "t": NSNumber(value: t)])
            Out.result("watch_context_updated", "wctx=\(id) ok")
        } catch {
            Out.result("watch_context_updated", "wctx=\(id) error=\(short(error))")
        }
        setStatus("sent \(id)")
        if probe {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.probeMessage(reason: "no_ack_after_60s") }
        }
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let id = fileTransfer.file.metadata?["id"] as? String ?? "?"
        let ms = sentAtMs[id].map { nowMs() - $0 } ?? -1
        Out.result("watch_file_finished", "id=\(id) error=\(errText(error)) ms=\(ms) outstanding=\(session.outstandingFileTransfers.count)")
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let id = userInfoTransfer.userInfo["wprobe"] as? String ?? "?"
        Out.result("watch_userinfo_finished", "wprobe=\(id) error=\(errText(error)) t=\(nowMs())")
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let keys = userInfo.keys.sorted().joined(separator: ",")
        if let ack = userInfo["ack"] as? String {
            let rtt = sentAtMs[ack].map { nowMs() - $0 } ?? -1
            Out.result("watch_ack_received", "ack=\(ack) keys=\(keys) roundtrip_ms=\(rtt) main=\(yn(Thread.isMainThread))")
            setStatus("ack \(ack)")
            if probe {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.probeMessage(reason: "after_ack") }
            }
        } else if let p = userInfo["probe"] as? String {
            Out.result("watch_userinfo_probe_received", "probe=\(p) keys=\(keys) t=\(nowMs())")
        } else {
            Out.result("watch_userinfo_other", "keys=\(keys)")
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let ack = applicationContext["ack"] as? String {
            let rtt = sentAtMs[ack].map { nowMs() - $0 } ?? -1
            Out.result("watch_context_received", "ack=\(ack) roundtrip_ms=\(rtt)")
        }
        if let p = applicationContext["pctx"] as? String {
            Out.result("watch_pcontext_received", "pctx=\(p) t=\(nowMs())")
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let ack = message["ack"] as? String ?? "?"
        let rtt = sentAtMs[ack].map { nowMs() - $0 } ?? -1
        Out.result("watch_message_ack_received", "ack=\(ack) roundtrip_ms=\(rtt)")
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        Out.result("watch_reachability_changed", "reachable=\(yn(session.isReachable)) content_pending=\(yn(session.hasContentPending)) outstanding_files=\(session.outstandingFileTransfers.count) outstanding_userinfo=\(session.outstandingUserInfoTransfers.count) t=\(nowMs())")
    }

    func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Out.result("watch_companion_installed_changed", "\(yn(session.isCompanionAppInstalled)) t=\(nowMs())")
    }

    private func probeMessage(reason: String) {
        guard !probed else { return }
        probed = true
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            Out.result("watch_message", "skipped reason=\(reason) reachable=\(yn(session.isReachable))")
            return
        }
        let t0 = nowMs()
        session.sendMessage(["ping": tag], replyHandler: { reply in
            let pong = reply["pong"] as? String ?? "?"
            Out.result("watch_message", "reply pong=\(pong) rtt_ms=\(nowMs() - t0) reason=\(reason)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.probeData() }
        }, errorHandler: { error in
            Out.result("watch_message", "error=\(short(error)) ms=\(nowMs() - t0) reason=\(reason)")
        })
    }

    /// Sends the 512,000-byte payload with sendMessageData; the phone replies
    /// with its SHA-256. On an error (payloadTooLarge expected), sends it in
    /// 64,000-byte chunks, one at a time.
    private func probeData() {
        let id = "\(runId)-\(tag)-data"
        let bytes = payload(size: Self.fileSize, tag: id)
        let t0 = nowMs()
        WCSession.default.sendMessageData(bytes, replyHandler: { reply in
            let match = String(decoding: reply, as: UTF8.self) == sha256Hex(bytes)
            Out.result("watch_data", "whole size=\(bytes.count) sha256_match=\(yn(match)) rtt_ms=\(nowMs() - t0)")
        }, errorHandler: { error in
            Out.result("watch_data_whole", "error=\(short(error)) ms=\(nowMs() - t0)")
            DispatchQueue.main.async { self.sendChunk(bytes, offset: 0, chunk: 64_000, t0: nowMs(), matched: 0) }
        })
    }

    private func sendChunk(_ bytes: Data, offset: Int, chunk: Int, t0: Int64, matched: Int) {
        if offset >= bytes.count {
            let n = (bytes.count + chunk - 1) / chunk
            Out.result("watch_data", "chunked size=\(bytes.count) chunks=\(n) sha256_match=\(yn(matched == n)) ms=\(nowMs() - t0)")
            return
        }
        let part = bytes.subdata(in: offset..<min(offset + chunk, bytes.count))
        WCSession.default.sendMessageData(part, replyHandler: { reply in
            let ok = String(decoding: reply, as: UTF8.self) == sha256Hex(part)
            DispatchQueue.main.async {
                self.sendChunk(bytes, offset: offset + chunk, chunk: chunk, t0: t0, matched: matched + (ok ? 1 : 0))
            }
        }, errorHandler: { error in
            Out.result("watch_data", "chunked error=\(short(error)) offset=\(offset) chunk=\(chunk) ms=\(nowMs() - t0)")
        })
    }
}
