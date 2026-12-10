package futbol.core.present

import futbol.core.Format
import futbol.core.MatchController
import futbol.core.Periods
import futbol.core.Strings
import futbol.core.UnitSystem

/**
 * Break screen for the four Break kinds (design "Presenters"; garmin/source/ui/HalftimeView.mc
 * onUpdate 89-149, `_refreshText` 152-163, `_drawScore` 168-191). The completed Period is the last
 * record of periodStats(). FULL TIME Break: only [title], [scoreText] and the Action_Bar
 * (ActOptions); the duration and Period rows are null. The Garmin hint "Press for 2nd half"
 * (NextPeriodHint, list (b)) becomes [nextPeriodName], which the Action_Bar shows.
 */
data class BreakModel(
    val kind: Periods.BreakKind,
    /** HALF TIME, EXTRA TIME, ET HALF TIME or FULL TIME. */
    val title: String,
    /** Break duration "mm:ss"; null in the FULL TIME Break. */
    val durationText: String?,
    /** Completed Period distance "3.21 km" or "--"; null in FULL TIME. */
    val distanceText: String?,
    /** Completed Period Playing Time, "--" without a Period; null in FULL TIME. */
    val playingTimeText: String?,
    /** Completed Period average HR; null when it has none (column not drawn) or in FULL TIME. */
    val avgHrText: String?,
    /** AvgLabel ("avg"). */
    val avgLabel: String,
    /** Completed Period Sideline time ("00:00" with none, "--" without a Period); null in FULL TIME. */
    val sidelineText: String?,
    /** "2-2" in the FULL TIME Break with score tracking on, else null. */
    val scoreText: String?,
    /** Name of the next Period ("2nd half", "1st ET half"); null in FULL TIME. */
    val nextPeriodName: String?,
    val locked: Boolean,
) {
    companion object {
        fun build(c: MatchController, distUnits: UnitSystem = UnitSystem.METRIC): BreakModel {
            val kind = c.breakKind()
            val title = Strings.text(Labels.breakTitleId(kind))
            val avg = Strings.text("AvgLabel")
            if (kind == Periods.BreakKind.BREAK_FULL_TIME) {
                val score = if (c.scoreEnabled()) Labels.scorePair(c.homeScore(), c.awayScore()) else null
                return BreakModel(kind, title, null, null, null, null, avg, null, score, null, c.isLocked())
            }
            val last = c.periodStats().lastOrNull()
            return BreakModel(
                kind = kind,
                title = title,
                durationText = Format.mmss(c.halftimeMs()),
                distanceText = if (last == null) Format.NO_VALUE else Labels.distanceText(last.distanceM, distUnits),
                playingTimeText = if (last == null) Format.NO_VALUE else Format.mmss(last.playingMs),
                avgHrText = last?.avgHr?.let { Format.metric(it, 0) },
                avgLabel = avg,
                sidelineText = if (last == null) Format.NO_VALUE else Format.mmss(last.sidelineMs),
                scoreText = null,
                nextPeriodName = Labels.periodName(c.getPeriod() + 1, c.numPeriods()),
                locked = c.isLocked(),
            )
        }
    }
}
