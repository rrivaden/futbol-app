package futbol.wear.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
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

/** Black background, grey and white text only (low-bit ambient and burn-in safe: no fills). */
@Composable
fun AmbientScreen(model: AmbientModel?) {
    Column(
        Modifier.fillMaxSize().background(Color.Black),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (model == null) return@Column
        Text(model.periodLabel, color = Color.Gray, fontSize = 18.sp)
        model.scoreText?.let { Text(it, color = Color.White, fontSize = 28.sp) }
        Text(model.clockText, color = Color.White, fontSize = 40.sp)
    }
}
