package futbol.core.live

import futbol.core.Format
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.Strings
import futbol.core.UnitSystem
import futbol.core.present.Labels

/** What the Companion's live screen shows (design "Live match view", Companion view; Requirement 19.4, 19.5). */
data class LiveViewModel(
    /** A status arrived less than 30 s ago. */
    val connected: Boolean,
    /** "Watch not connected" when not [connected], else null. */
    val notConnectedText: String?,
    /** "1H", "2H", "ET1", "ET2"; the Break title in a Break; PENALTIES; Full time; "--" without a status. */
    val periodLabel: String,
    /** Clock value shown (before count-down formatting); null without a status. */
    val shownClockMs: Long?,
    val clockText: String,
    /** "+mm:ss" with Stoppage Time and not counting down, else null; "--" without a status. */
    val stoppageText: String?,
    /** Score texts; null when score tracking is off; "--" without a status. */
    val homeScoreText: String?,
    val awayScoreText: String?,
    val playingTimeText: String,
    /** "On pitch" or "Sideline"; "--" without a status. */
    val pitchText: String,
    val distanceText: String,
    val hrText: String,
)

/**
 * Companion live view presenter. While `clockRunning`, the clock (and the Stoppage Time derived
 * from it) advances by the phone's monotonic time since receipt, at most 30 s: from 30 s on the
 * view shows "Watch not connected" and the clock stays at `clockMs + 30 000`. Other values stay
 * as sent. Texts follow `DataPageModel`.
 */
object LiveView {
    const val TIMEOUT_MS = 30_000L

    fun present(status: LiveStatus?, msSinceReceipt: Long, distUnits: UnitSystem = UnitSystem.METRIC): LiveViewModel {
        val nc = Strings.text("WatchNotConnected")
        if (status == null) {
            val no = Format.NO_VALUE
            return LiveViewModel(false, nc, no, null, no, no, no, no, no, no, no, no)
        }
        val delta = msSinceReceipt.coerceIn(0L, TIMEOUT_MS)
        val connected = msSinceReceipt < TIMEOUT_MS
        val shown = if (status.clockRunning) status.clockMs + delta else status.clockMs
        val len = status.periodLengthMs
        val counting = Format.isCountingDown(shown, len, status.countDown)
        val stop = if (shown > len) shown - len else 0L
        return LiveViewModel(
            connected = connected,
            notConnectedText = if (connected) null else nc,
            periodLabel = periodLabel(status),
            shownClockMs = shown,
            clockText = Format.mmss(Format.displayClockMs(shown, len, status.countDown)),
            stoppageText = if (!counting && stop > 0) Format.plusMmss(stop) else null,
            homeScoreText = status.home?.let { Format.metric(it, 0) },
            awayScoreText = status.away?.let { Format.metric(it, 0) },
            playingTimeText = Format.mmss(status.playingMs),
            pitchText = Strings.text(if (status.onPitch) "ActOnPitch" else "Sideline"),
            distanceText = Labels.distanceText(status.distanceM, distUnits),
            hrText = Format.metric(status.hr, 0),
        )
    }

    /** Number of Periods is forced to 2 on the new watch apps. */
    private fun periodLabel(s: LiveStatus): String = when (s.state) {
        MatchState.Id.PLAYING, MatchState.Id.PAUSED -> Periods.label(s.period, 2)
        MatchState.Id.HALFTIME -> Strings.text(Labels.breakTitleId(Periods.breakKind(s.period, 2)))
        MatchState.Id.FULL_TIME -> Strings.text(Labels.breakTitleId(Periods.BreakKind.BREAK_FULL_TIME))
        MatchState.Id.SHOOTOUT -> Strings.text("PenaltiesTitle")
        MatchState.Id.SUMMARY, MatchState.Id.SAVE_MENU -> Strings.text("FullTime")
        MatchState.Id.PRE_MATCH -> Format.NO_VALUE
    }
}
