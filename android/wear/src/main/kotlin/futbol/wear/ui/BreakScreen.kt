package futbol.wear.ui
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.BreakModel
/** Halftime, ET break and Full Time: title, break clock, score, the finished Period's stats. */
@Composable
fun BreakScreen(m: BreakModel) {
    Column(
        Modifier.fillMaxSize().testTag("screen:BREAK"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(m.title, color = WearColors.stoppage, fontSize = 18.sp)
        m.durationText?.let { Text(it, color = WearColors.text, fontSize = 28.sp) }
        m.scoreText?.let { Text(it, color = WearColors.text, fontSize = 18.sp) }
        m.distanceText?.let { Text(it, color = WearColors.muted, fontSize = 13.sp) }
        m.playingTimeText?.let { Text(it, color = WearColors.muted, fontSize = 13.sp) }
        m.avgHrText?.let { Text(m.avgLabel + " " + it, color = WearColors.muted, fontSize = 13.sp) }
        m.sidelineText?.let { Text(it, color = WearColors.muted, fontSize = 13.sp) }
        m.nextPeriodName?.let { Text(it, color = WearColors.accent, fontSize = 13.sp) }
        if (m.locked) Text("\uD83D\uDD12", fontSize = 12.sp)
    }
}
