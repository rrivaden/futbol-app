package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.SidelineModel
/**
 * Sideline (PAUSED) screen. Its quadrants match `InputPolicy.onTap`: top-left Resume, top-right
 * Stop, bottom half End half (confirmed first). The taps come from the root detector; the
 * labels here only show the regions.
 */
@Composable
fun SidelineScreen(m: SidelineModel) {
    Column(Modifier.fillMaxSize().testTag("screen:PAUSED")) {
        Row(Modifier.fillMaxWidth().weight(1f)) {
            Box(Modifier.weight(1f).fillMaxHeight().background(WearColors.accent.copy(alpha = 0.25f)), contentAlignment = Alignment.Center) {
                Text(m.resumeLabel, color = WearColors.accent, fontSize = 14.sp)
            }
            Box(Modifier.weight(1f).fillMaxHeight().background(WearColors.bad.copy(alpha = 0.25f)), contentAlignment = Alignment.Center) {
                Text(m.stopLabel, color = WearColors.bad, fontSize = 14.sp)
            }
        }
        Column(Modifier.fillMaxWidth().weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(m.title + " \u00B7 " + m.periodLabel, color = WearColors.muted, fontSize = 12.sp)
            Text(m.clockText, color = WearColors.text, fontSize = 24.sp)
            m.countDownText?.let { Text(it, color = WearColors.muted, fontSize = 12.sp) }
            m.stoppageText?.let { Text(it, color = WearColors.stoppage, fontSize = 12.sp) }
            Text(m.playingTimeText, color = WearColors.muted, fontSize = 12.sp)
            Text(m.endHalfLabel, color = WearColors.stoppage, fontSize = 13.sp)
            if (m.locked) Text("\uD83D\uDD12", fontSize = 12.sp)
        }
    }
}
