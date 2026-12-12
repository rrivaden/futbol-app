import Foundation

/// Match Clock, ported from garmin/source/core/MatchClock.mc. Runs from kickoff until the user
/// ends the Period, whatever the pauses (Req 2.2, 4.10). `start` without `reset` continues
/// from the frozen value (Req 6.8). Times are `Int64` ms.
public final class MatchClock {
    private let time: TimeSource
    private var accumulatedMs: Int64 = 0
    private var startMs: Int64 = 0
    private var running = false

    public init(_ time: TimeSource) {
        self.time = time
    }

    /// Value 0, stopped.
    public func reset() {
        accumulatedMs = 0
        startMs = 0
        running = false
    }

    /// startMs = now. No-op while running, so a repeated start drops no time.
    public func start() {
        if !running {
            startMs = time.nowMs()
            running = true
        }
    }

    /// accumulatedMs += now - startMs. No-op while stopped.
    public func stop() {
        if running {
            accumulatedMs += time.nowMs() - startMs
            running = false
        }
    }

    public func isRunning() -> Bool { running }

    /// accumulatedMs + (running ? now - startMs : 0).
    public func valueMs() -> Int64 {
        running ? accumulatedMs + (time.nowMs() - startMs) : accumulatedMs
    }

    /// max(0, valueMs - halfLengthMin * 60000) (Req 4.3).
    public func stoppageMs(_ halfLengthMin: Int) -> Int64 {
        let s = valueMs() - Int64(halfLengthMin) * 60000
        return s > 0 ? s : 0
    }
}
