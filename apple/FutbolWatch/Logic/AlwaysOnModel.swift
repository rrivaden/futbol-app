import Foundation
import FutbolCore

/// The Always On reduced view (design "Input on watchOS", `isLuminanceReduced`): Period, score
/// and the Match Clock as a `Text(timerInterval:)` the system advances while the screen is
/// dimmed. While the clock runs (Playing, Sideline) it counts up from the Period's kickoff, or
/// down to the Period Length when Count down is on and the half is not due; otherwise the
/// clock is a fixed text.
struct AlwaysOnModel: Equatable, Sendable {
    /// "1H", "2H", "P3", "ET1", "ET2".
    var periodLabel: String
    /// "2-1"; nil when score tracking is off for this Match.
    var scoreText: String?
    /// True while the Match Clock runs.
    var running: Bool
    var countsDown: Bool
    /// The `timerInterval` bounds (epoch ms). Count up: kickoff of the clock to far ahead;
    /// count down: now to the end of the Period Length.
    var timerStartEpochMs: Int64
    var timerEndEpochMs: Int64
    /// The clock text when it does not run.
    var fixedText: String

    /// Count-up interval length; the view only shows elapsed time from its start.
    static let countUpSpanMs: Int64 = 6 * 3_600_000

    /// Nil in PreMatch (no Match in progress).
    static func build(_ c: MatchController, _ settings: SettingsModel, nowEpochMs: Int64) -> AlwaysOnModel? {
        let st = c.getState()
        if st == .preMatch { return nil }
        let clock = max(0, c.clockMs())
        let halfMs = c.periodLengthMs()
        let down = Format.isCountingDown(clock, halfMs, settings.clockDown())
        let running = st == .playing || st == .paused
        let start: Int64
        let end: Int64
        if down {
            start = nowEpochMs
            end = nowEpochMs + max(0, halfMs - clock)
        } else {
            start = nowEpochMs - clock
            end = start + countUpSpanMs
        }
        let score = c.scoreEnabled()
            ? Format.metric(c.homeScore(), decimals: 0) + "-" + Format.metric(c.awayScore(), decimals: 0)
            : nil
        return AlwaysOnModel(
            periodLabel: Periods.label(max(1, c.getPeriod()), settings.numPeriods()),
            scoreText: score,
            running: running,
            countsDown: down,
            timerStartEpochMs: start,
            timerEndEpochMs: end,
            fixedText: Format.mmss(Format.displayClockMs(clock, halfMs, settings.clockDown()))
        )
    }
}

/// Distance and speed units from the locale's measurement system (Requirement 6.4): the US
/// system gives statute units, every other one (metric, and the UK system, as on Wear) metric.
enum LocaleUnits {
    static func units(_ locale: Locale) -> UnitSystem {
        locale.measurementSystem == .us ? .statute : .metric
    }

    static func current() -> UnitSystem { units(Locale.autoupdatingCurrent) }
}
