import Foundation

/// Per-Period stats (Garmin `PeriodStats.mc`). Produced only by `PeriodStatsAccumulator`.
/// Missing data is nil, never zero (Req 5.5, 5.6).
public struct PeriodStats: Equatable, Sendable {
    /// 1..4, never nil.
    public var period: Int
    /// Match Clock at end, includes stoppage.
    public var durationMs: Int64
    /// 0 if none.
    public var stoppageMs: Int64
    /// Time On pitch in this Period, <= durationMs.
    public var playingMs: Int64
    /// Time on the Sideline in this Period.
    public var sidelineMs: Int64
    /// Nil: no distance data, or playingMs == 0.
    public var distanceM: Double?
    /// Nil: no HR sample while On pitch.
    public var avgHr: Int?
    public var maxHr: Int?
    public var maxSpeedMps: Double?

    public init(
        period: Int, durationMs: Int64 = 0, stoppageMs: Int64 = 0, playingMs: Int64 = 0,
        sidelineMs: Int64 = 0, distanceM: Double? = nil, avgHr: Int? = nil, maxHr: Int? = nil,
        maxSpeedMps: Double? = nil
    ) {
        self.period = period
        self.durationMs = durationMs
        self.stoppageMs = stoppageMs
        self.playingMs = playingMs
        self.sidelineMs = sidelineMs
        self.distanceM = distanceM
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.maxSpeedMps = maxSpeedMps
    }
}
