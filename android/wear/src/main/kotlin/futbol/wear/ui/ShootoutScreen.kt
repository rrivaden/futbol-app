package futbol.wear.ui
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.ShootoutModel
@Composable
private fun MarksRow(label: String, score: String, marks: ShootoutModel.Marks, colour: Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, color = colour, fontSize = 13.sp)
        Text(score, color = WearColors.text, fontSize = 20.sp)
        marks.hiddenText?.let { Text(it, color = WearColors.muted, fontSize = 11.sp) }
        marks.kicks.forEach { scored ->
            Text(if (scored) "\u25CF" else "\u2715", color = if (scored) WearColors.accent else WearColors.bad, fontSize = 13.sp)
        }
    }
}
/**
 * Shootout: taps by quadrant (left home, right away; top scored, bottom missed) come from the
 * root detector through `InputPolicy.onTap`.
 */
@Composable
fun ShootoutScreen(m: ShootoutModel) {
    Column(
        Modifier.fillMaxSize().testTag("screen:SHOOTOUT"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(m.title, color = WearColors.text, fontSize = 15.sp)
        m.matchScoreText?.let { Text(it, color = WearColors.muted, fontSize = 13.sp) }
        MarksRow(m.homeLabel, m.homeScoreText, m.home, WearColors.home)
        MarksRow(m.awayLabel, m.awayScoreText, m.away, WearColors.away)
        if (m.decided) Text("\u2713", color = WearColors.accent, fontSize = 16.sp, modifier = Modifier.testTag("decided"))
        if (m.locked) Text("\uD83D\uDD12", fontSize = 12.sp)
    }
}
