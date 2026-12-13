import Foundation

/// What the Companion's live screen shows (design "Live match view", Companion view;
/// Requirements 19.4, 19.5). Port of android/core/src/main/kotlin/futbol/core/live/LiveView.kt.
public struct LiveViewModel: Equatable, Sendable {
    /// A status arrived less than 30 s ago.
    public var connected: Bool
    /// "Watch not connected" when not `connected`, else nil.
    public var notConnectedText: String?
    /// "1H", "2H", "ET1", "ET2"; the Break title in a Break; PENALTIES; Full time; "--" without a status.
    public var periodLabel: String
    /// Clock value shown (before count-down formatting); nil without a status.
    public var shownClockMs: Int64?
    public var clockText: String
    /// "+mm:ss" with Stoppage Time and not counting down, else nil; "--" without a status.
    public var stoppageText: String?
    /// Score texts; nil when score tracking is off; "--" without a status.
    public var homeScoreText: String?
    public var awayScoreText: String?
    public var playingTimeText: String
    /// "On pitch" or "Sideline"; "--" without a status.
    public var pitchText: String
    public var distanceText: String
    public var hrText: String
}

/// Companion live view presenter. While `clockRunning`, the clock (and the Stoppage Time derived
/// from it) advances by the phone's monotonic time since receipt, at most 30 s: from 30 s on the
/// view shows "Watch not connected" and the clock stays at `clockMs + 30 000`. Other values stay
/// as sent. Texts follow `DataPageModel`.
public enum LiveView {
    public static let timeoutMs: Int64 = 30_000

    public static func present(_ status: LiveStatus?, _ msSinceReceipt: Int64, _ distUnits: UnitSystem = .metric) -> LiveViewModel {
        let nc = Strings.text("WatchNotConnected")
        guard let status else {
            let no = Format.noValue
            return LiveViewModel(
                connected: false, notConnectedText: nc, periodLabel: no, shownClockMs: nil, clockText: no,
                stoppageText: no, homeScoreText: no, awayScoreText: no, playingTimeText: no, pitchText: no,
                distanceText: no, hrText: no
            )
        }
        let delta = min(max(msSinceReceipt, 0), timeoutMs)
        let connected = msSinceReceipt < timeoutMs
        let shown = status.clockRunning ? status.clockMs + delta : status.clockMs
        let len = status.periodLengthMs
        let counting = Format.isCountingDown(shown, len, status.countDown)
        let stop = shown > len ? shown - len : 0
        return LiveViewModel(
            connected: connected,
            notConnectedText: connected ? nil : nc,
            periodLabel: periodLabel(status),
            shownClockMs: shown,
            clockText: Format.mmss(Format.displayClockMs(shown, len, status.countDown)),
            stoppageText: !counting && stop > 0 ? Format.plusMmss(stop) : nil,
            homeScoreText: status.home.map { Format.metric($0, decimals: 0) },
            awayScoreText: status.away.map { Format.metric($0, decimals: 0) },
            playingTimeText: Format.mmss(status.playingMs),
            pitchText: Strings.text(status.onPitch ? "ActOnPitch" : "Sideline"),
            distanceText: Labels.distanceText(status.distanceM, distUnits),
            hrText: Format.metric(status.hr, decimals: 0)
        )
    }

    /// Number of Periods is forced to 2 on the new watch apps.
    private static func periodLabel(_ s: LiveStatus) -> String {
        switch s.state {
        case .playing, .paused: return Periods.label(s.period, 2)
        case .halftime: return Strings.text(Labels.breakTitleId(Periods.breakKind(s.period, 2)))
        case .fullTime: return Strings.text(Labels.breakTitleId(.breakFullTime))
        case .shootout: return Strings.text("PenaltiesTitle")
        case .summary, .saveMenu: return Strings.text("FullTime")
        case .preMatch: return Format.noValue
        }
    }
}
