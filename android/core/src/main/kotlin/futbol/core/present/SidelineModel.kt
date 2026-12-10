package futbol.core.present

import futbol.core.Format
import futbol.core.MatchController
import futbol.core.Periods
import futbol.core.SettingsModel
import futbol.core.Strings

/**
 * Sideline screen, the PAUSED state (design "Presenters"; garmin/source/ui/PausedView.mc onUpdate
 * 120-160 and `_drawPeriod` 163-182). Three tap areas: Resume (top-left), Stop (top-right),
 * End half (bottom). [playingTimeText] is listed by the design; the Garmin screen does not draw
 * it (PausedView header line 25), so a UI may leave it out.
 */
data class SidelineModel(
    /** Sideline. */
    val title: String,
    /** "1H", "2H", "ET1", ... */
    val periodLabel: String,
    val countingDown: Boolean,
    /** ClockLeft, null unless [countingDown]. */
    val countDownText: String?,
    /** "+mm:ss" when stoppage > 0, else null. */
    val stoppageText: String?,
    /** Match Clock, shown dimmed (MUTED). */
    val clockText: String,
    /** Playing Time of the current Period. */
    val playingTimeText: String,
    /** Resume, Stop, "End 1st half". */
    val resumeLabel: String,
    val stopLabel: String,
    val endHalfLabel: String,
    val locked: Boolean,
) {
    companion object {
        fun build(c: MatchController, settings: SettingsModel): SidelineModel {
            val halfMs = c.periodLengthMs()
            val down = settings.clockDown()
            val counting = Format.isCountingDown(c.clockMs(), halfMs, down)
            val stop = c.stoppageMs()
            val n = settings.numPeriods()
            return SidelineModel(
                title = Strings.text("Sideline"),
                periodLabel = Periods.label(c.getPeriod(), n),
                countingDown = counting,
                countDownText = if (counting) Strings.text("ClockLeft") else null,
                stoppageText = if (stop > 0) Format.plusMmss(stop) else null,
                clockText = Format.mmss(Format.displayClockMs(c.clockMs(), halfMs, down)),
                playingTimeText = Format.mmss(c.periodPlayingMs()),
                resumeLabel = Strings.text("Resume"),
                stopLabel = Strings.text("Stop"),
                endHalfLabel = Labels.endHalfLabel(c.getPeriod(), n, false),
                locked = c.isLocked(),
            )
        }
    }
}
