package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import futbol.core.Format
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.SettingsModel
/**
 * The ambient (Always On) screen of a Match in progress (design "Wear OS app", Ambient): Period
 * label, score and the Match Clock in whole minutes, redrawn on each ambient update (about once a
 * minute). Built by MatchService with the other presenter models so Compose never reads the Core.
 */
data class AmbientModel(
    /** "1H", "2H", "P3", "ET1", "ET2". */
    val periodLabel: String,
    /** "2-1" ("--" for a missing side); null when score tracking is off for this Match. */
    val scoreText: String?,
    /** Match Clock in minutes, e.g. "12'": count up rounds down, count down rounds up (time left). */
    val clockText: String,
) {
    /**
     * Home and Away pill texts (watch-ui-redesign "Ambient (Wear OS)"); null when score tracking
     * is off. Taken from [scoreText], whose two sides are `Format.metric` of the Core's Int
     * scores (digits only), so they stay out of equals and the existing callers are unchanged.
     */
    val homeScoreText: String? get() = side(0)
    val awayScoreText: String? get() = side(1)
    private fun side(i: Int): String? = scoreText?.split('-')?.takeIf { it.size == 2 }?.get(i)
    companion object {
        /** Null on PreMatch (no Match in progress): the ambient screen is then blank. */
        fun build(c: MatchController, settings: SettingsModel): AmbientModel? {
            if (c.getState() == MatchState.Id.PRE_MATCH) return null
            val clock = c.clockMs().coerceAtLeast(0L)
            val halfMs = c.periodLengthMs()
            val down = settings.clockDown()
            val shown = Format.displayClockMs(clock, halfMs, down)
            val minutes = if (Format.isCountingDown(clock, halfMs, down)) (shown + 59_999) / 60_000 else shown / 60_000
            val score = if (c.scoreEnabled()) Format.metric(c.homeScore(), 0) + "-" + Format.metric(c.awayScore(), 0) else null
            return AmbientModel(
                periodLabel = Periods.label(c.getPeriod().coerceAtLeast(1), settings.numPeriods()),
                scoreText = score,
                clockText = "$minutes'",
            )
        }
    }
}
/**
 * The ambient screen on the awake Data Page 0 layout of the same shape (Requirement 7.6): the
 * same root structure as MatchUi (a box of the `content` box's size above the Action_Bar, the
 * header drawn from the root), outline score pills, the minute clock, the progress and metrics
 * rows kept as empty space, and the Action_Bar as an outline with [actionLabel]. TEXT and MUTED
 * only, no fills. When [model] is null (PreMatch) nothing is drawn, the header included.
 */
@Composable
fun AmbientScreen(model: AmbientModel?, actionLabel: String? = null) {
    Box(Modifier.fillMaxSize().background(WearColors.bg)) {
        if (model == null) return@Box
        val inset = if (LocalConfiguration.current.isScreenRound) WearMetrics.ringInset else 0.dp
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.fillMaxWidth().weight(1f)) {
                WearMatchScaffold(pageCount = 2, page = 0, headerExtra = inset, showIndicator = false) {
                    DataPage0Body(Page0.ambient(model))
                }
            }
            AmbientActionBar(actionLabel)
        }
        HeaderTime(model.periodLabel, WearColors.muted, ringInset = inset)
    }
}
