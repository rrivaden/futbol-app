import Foundation

/// GPS fix quality shown before kickoff (Garmin `PreMatchView.gpsStatus`).
public enum GpsQuality: Int, CaseIterable, Sendable {
    case none, weak, ok

    /// The vector and presenter name (`NONE`, `WEAK`, `OK`).
    public var vectorName: String {
        switch self {
        case .none: return "NONE"
        case .weak: return "WEAK"
        case .ok: return "OK"
        }
    }
}

/// Plain optional activity values (Garmin `MetricsSnapshot`). A missing platform reading gives
/// nil; an all-nil snapshot has `gps` `.none`.
// shortcut: Double instead of Float, vectors compare within 0.001
public struct MetricsSnapshot: Equatable, Sendable {
    /// Platform active duration (ms); diagnostic only.
    public var timerTimeMs: Int64?
    /// Wall-clock time since the first start() of the Match (ms), pauses included; nil before kickoff.
    public var elapsedTimeMs: Int64?
    public var distanceM: Double?
    public var hr: Int?
    public var avgHr: Int?
    public var maxHr: Int?
    public var speedMps: Double?
    public var maxSpeedMps: Double?
    public var calories: Int?
    public var gps: GpsQuality
    public var hrSensorOk: Bool?

    public init(
        timerTimeMs: Int64? = nil,
        elapsedTimeMs: Int64? = nil,
        distanceM: Double? = nil,
        hr: Int? = nil,
        avgHr: Int? = nil,
        maxHr: Int? = nil,
        speedMps: Double? = nil,
        maxSpeedMps: Double? = nil,
        calories: Int? = nil,
        gps: GpsQuality = .none,
        hrSensorOk: Bool? = nil
    ) {
        self.timerTimeMs = timerTimeMs
        self.elapsedTimeMs = elapsedTimeMs
        self.distanceM = distanceM
        self.hr = hr
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.speedMps = speedMps
        self.maxSpeedMps = maxSpeedMps
        self.calories = calories
        self.gps = gps
        self.hrSensorOk = hrSensorOk
    }
}
