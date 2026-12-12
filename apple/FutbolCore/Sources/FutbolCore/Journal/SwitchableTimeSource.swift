import Foundation

/// A `TimeSource` whose delegate can be switched. The controller builds its `MatchClock` and
/// `PeriodStatsAccumulator` on this source once; replay points it at a `ReplayTime` and then
/// back at the live source, so the clocks keep their `TimeSource`.
final class SwitchableTimeSource: TimeSource {
    var delegate: TimeSource

    init(_ delegate: TimeSource) {
        self.delegate = delegate
    }

    func nowMs() -> Int64 { delegate.nowMs() }
    func epochMs() -> Int64 { delegate.epochMs() }
}

/// Replay time: `now` is set from each entry's `t`; the wall clock is `refEpoch + (now - refNow)`,
/// anchored at each entry that carries `epochMs` (both 0 until anchored).
final class ReplayTime: TimeSource {
    var now: Int64 = 0
    private var refNow: Int64 = 0
    private var refEpoch: Int64 = 0

    /// Anchors the wall clock: `epochMs` at monotonic `atNow`.
    func anchor(_ atNow: Int64, _ epochMs: Int64) {
        refNow = atNow
        refEpoch = epochMs
    }

    func nowMs() -> Int64 { now }
    func epochMs() -> Int64 { refEpoch + (now - refNow) }
}
