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
import futbol.core.present.PreMatchModel
/** PreMatch: title, GPS and HR status, half length and the "n not synced" line (when > 0). */
@Composable
fun PreMatchScreen(m: PreMatchModel) {
    Column(
        Modifier.fillMaxSize().testTag("screen:PRE_MATCH"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(m.title, color = WearColors.text, fontSize = 18.sp)
        Text("\u25CE " + m.gpsText, color = m.gpsTextColor.color, fontSize = 14.sp)
        Text("\u2665 " + m.hrText, color = m.hrTextColor.color, fontSize = 14.sp)
        Text(m.halfText, color = WearColors.muted, fontSize = 14.sp)
        m.unsyncedText?.let { Text(it, color = WearColors.stoppage, fontSize = 12.sp, modifier = Modifier.testTag("unsynced")) }
    }
}
