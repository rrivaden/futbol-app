import Foundation
import FutbolCore
#if canImport(os)
import os
#endif

/// The `WCSession` surface of `LiveSender` (`Platform/WCSessionAdapter`). `onError` runs on the
/// main actor when `sendMessageData` fails.
@MainActor
protocol LiveSessionLike: AnyObject {
    var isReachable: Bool { get }
    func sendMessageData(_ data: Data, onError: @escaping @MainActor @Sendable (String) -> Void)
}

/// Live view, watch side (design "Live match view"; Requirements 19.1 to 19.3). Port of Android
/// `LiveSender` (task 6.29) over WatchConnectivity. The phone's lease is a `didReceiveMessage`
/// of exactly `["live": "open"]` or `["live": "close"]` (valid 30 s, `LiveScheduler.leaseMs`);
/// `poll` runs on every tick and after every intent (`MatchHost.refresh`). A due `seq` is built
/// with `LiveStatusBuilder`, encoded with `LiveStatusCodec` and sent with `sendMessageData` only
/// while `isReachable`; a failed send is dropped (no queue, no retry: the next due status
/// replaces it). A lease with no Match in progress is kept. Main actor only.
@MainActor
final class LiveSender {
    static let tag = "LiveSender"
    static let liveKey = "live"
    static let open = "open"
    static let close = "close"

    private let session: LiveSessionLike
    private let controller: MatchController
    private let settings: SettingsModel
    private let time: TimeSource
    private let log: Logger
    private let scheduler = LiveScheduler()
    /// Statuses sent and dropped (tests and diagnostics).
    private(set) var sent = 0
    private(set) var dropped = 0

    /// Task 9.33: persisted "Futbol.Live ..." lines (notice level, so `log show` reads them after
    /// a sync-e2e run, scripts/apple.sh `e2e_watch_live`): lease received, each status sent,
    /// each drop with its reason. Seq numbers and sizes only (15.4). No-op off Apple platforms.
    static func trace(_ msg: String) {
        #if canImport(os)
        os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "io.github.rrivaden.futbol.watchkitapp", category: tag)
            .notice("\(msg, privacy: .public)")
        #endif
    }
    init(session: LiveSessionLike, controller: MatchController, settings: SettingsModel, time: TimeSource, log: Logger) {
        self.session = session
        self.controller = controller
        self.settings = settings
        self.time = time
        self.log = log
    }

    /// `WatchSync` extension: takes a `["live": …]` message; any other message is not its own.
    func handle(_ m: WCIncoming) -> Bool {
        guard case .messageDict(let d) = m, d.keys.contains(Self.liveKey) else { return false }
        Self.trace("Futbol.Live lease \(d[Self.liveKey] ?? "?") received (\(d.count) key(s))")
        switch (d.count, d[Self.liveKey]) {
        case (1, Self.open): scheduler.onLease(true, time.nowMs())
        case (1, Self.close): scheduler.onLease(false, time.nowMs())
        default:
            log.w(Self.tag, "live message ignored: unknown value")
            return true
        }
        poll()
        return true
    }

    func leaseValid() -> Bool { scheduler.leaseValid(time.nowMs()) }

    /// Sends a status when the scheduler says one is due; returns its `seq`, or nil.
    @discardableResult
    func poll() -> Int64? {
        guard let seq = scheduler.poll(LiveScheduler.Snapshot.of(controller), time.nowMs()) else { return nil }
        guard session.isReachable else {
            dropped += 1
            log.d(Self.tag, "live status \(seq) dropped: not reachable")
            Self.trace("Futbol.Live dropped seq=\(seq): not reachable")
            return seq
        }
        let bytes = LiveStatusCodec.encode(LiveStatusBuilder.build(controller, settings, seq: seq))
        sent += 1
        Self.trace("Futbol.Live sent seq=\(seq) bytes=\(bytes.count)")
        session.sendMessageData(bytes) { [weak self] err in
            guard let self else { return }
            self.dropped += 1
            self.log.d(Self.tag, "live status \(seq) dropped: \(err)")
            Self.trace("Futbol.Live dropped seq=\(seq): send error \(err)")
        }
        return seq
    }
}
