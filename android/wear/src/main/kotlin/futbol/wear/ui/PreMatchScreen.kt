package futbol.wear.ui
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import futbol.core.present.PreMatchModel
/** A status chip: the [icon] and [text] in [colour], in a 1.5 dp outline capsule unless [plain]. */
@Composable
private fun StatusChip(icon: WearIcon, text: String, colour: Color, plain: Boolean) {
    val shape = RoundedCornerShape(50)
    Row(
        (if (plain) Modifier else Modifier.border(1.5.dp, colour, shape)).padding(horizontal = 8.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Glyph(icon, colour, 14.dp)
        Line(text, WearType.label, colour)
    }
}
@Composable
private fun Unsynced(m: PreMatchModel) {
    m.unsyncedText?.let {
        Row(Modifier.testTag("unsynced"), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            Glyph(WearIcon.SYNC, WearColors.muted, 14.dp)
            Line(it, WearType.label, WearColors.muted)
        }
    }
}
/**
 * PreMatch (the app name is the header title): half length, GPS and HR status chips (icon by
 * state, outline in the status colour) and the "n not synced" line when > 0. Variants: B chips
 * without outlines on two lines; C without the unsynced line.
 */
@Composable
fun PreMatchScreen(m: PreMatchModel) {
    val gps = WearIcon.gps(m.gps)
    val hr = if (m.hrOk) WearIcon.HEART else WearIcon.HEART_NONE
    Box(Modifier.fillMaxSize().testTag("screen:PRE_MATCH")) {
        FitFirst(
            "prematch",
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    FitText(m.halfText, WearType.preMatchHalf, WearColors.text, Modifier.fillMaxWidth())
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        StatusChip(gps, m.gpsText, m.gpsTextColor.ink, plain = false)
                        StatusChip(hr, m.hrText, m.hrTextColor.ink, plain = false)
                    }
                    Unsynced(m)
                }
            },
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    FitText(m.halfText, WearType.preMatchHalf, WearColors.text, Modifier.fillMaxWidth())
                    StatusChip(gps, m.gpsText, m.gpsTextColor.ink, plain = true)
                    StatusChip(hr, m.hrText, m.hrTextColor.ink, plain = true)
                    Unsynced(m)
                }
            },
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    FitText(m.halfText, capped(WearType.preMatchHalf), WearColors.text, Modifier.fillMaxWidth())
                    StatusChip(gps, m.gpsText, m.gpsTextColor.ink, plain = true)
                    StatusChip(hr, m.hrText, m.hrTextColor.ink, plain = true)
                }
            },
            modifier = Modifier.fillMaxSize(),
        )
    }
}
