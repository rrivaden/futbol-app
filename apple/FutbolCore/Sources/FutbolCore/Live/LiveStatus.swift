import Foundation

/// Live_Status (design "Live match view", Requirement 19.7): the watch's read model at one moment.
/// `home` and `away` are nil (absent in the JSON) when score tracking is off; `distanceM` and
/// `hr` are nil when the watch shows "--". `playingMs` is the Match's total Playing Time.
/// Port of android/core/src/main/kotlin/futbol/core/live/LiveStatus.kt.
public struct LiveStatus: Equatable, Sendable {
    public static let schema: Int64 = 1
    public static let maxMs: Int64 = 6 * 3_600_000
    public static let periodLengthMinMs: Int64 = 60_000
    public static let periodLengthMaxMs: Int64 = 3_600_000
    public static let scoreMax = 255
    public static let distanceMaxM = 50_000.0
    public static let hrMin = 20
    public static let hrMax = 250

    public var seq: Int64
    public var state: MatchState.Id
    public var period: Int
    public var clockMs: Int64
    public var clockRunning: Bool
    public var countDown: Bool
    public var periodLengthMs: Int64
    public var stoppageMs: Int64
    public var home: Int?
    public var away: Int?
    public var playingMs: Int64
    public var onPitch: Bool
    public var distanceM: Double?
    public var hr: Int?

    public init(
        _ seq: Int64, _ state: MatchState.Id, _ period: Int, _ clockMs: Int64, _ clockRunning: Bool,
        _ countDown: Bool, _ periodLengthMs: Int64, _ stoppageMs: Int64, _ home: Int?, _ away: Int?,
        _ playingMs: Int64, _ onPitch: Bool, _ distanceM: Double?, _ hr: Int?
    ) {
        self.seq = seq
        self.state = state
        self.period = period
        self.clockMs = clockMs
        self.clockRunning = clockRunning
        self.countDown = countDown
        self.periodLengthMs = periodLengthMs
        self.stoppageMs = stoppageMs
        self.home = home
        self.away = away
        self.playingMs = playingMs
        self.onPitch = onPitch
        self.distanceM = distanceM
        self.hr = hr
    }
}
