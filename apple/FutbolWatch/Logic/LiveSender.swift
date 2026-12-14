import Foundation
import FutbolCore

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
            return seq
        }
        let bytes = LiveStatusCodec.encode(LiveStatusBuilder.build(controller, settings, seq: seq))
        sent += 1
        session.sendMessageData(bytes) { [weak self] err in
            guard let self else { return }
            self.dropped += 1
            self.log.d(Self.tag, "live status \(seq) dropped: \(err)")
        }
        return seq
    }
}
