package futbol.wear.ui
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.DataPageModel
/** Lock and no-GPS markers shared by the data pages. */
@Composable
private fun Markers(locked: Boolean, noGps: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (locked) Text("\uD83D\uDD12", fontSize = 12.sp, modifier = Modifier.testTag("locked"))
        if (noGps) Text("GPS \u2715", color = WearColors.bad, fontSize = 12.sp, modifier = Modifier.testTag("noGps"))
    }
}
/**
 * The Data Page 0 progress ring, drawn at full-screen level behind the content as on Garmin: a
 * circle concentric with the screen (the shorter side on a non-round screen) near the edge, DIM
 * track plus accent (amber in stoppage) progress from 12 o'clock clockwise.
 */
@Composable
fun ProgressRing(p: DataPageModel.Primary, modifier: Modifier = Modifier) {
    Canvas(modifier.fillMaxSize().testTag("ring")) {
        val w = 6.dp.toPx()
        val d = minOf(size.width, size.height) - 2 * 4.dp.toPx() - w
        val tl = androidx.compose.ui.geometry.Offset((size.width - d) / 2, (size.height - d) / 2)
        val sz = androidx.compose.ui.geometry.Size(d, d)
        drawArc(WearColors.dim, -90f, 360f, false, tl, sz, style = Stroke(w))
        drawArc(if (p.inStoppage) WearColors.stoppage else WearColors.accent, -90f, (360 * p.ringFraction).toFloat(), false, tl, sz, style = Stroke(w))
    }
}

/** Data page 0: score pills (amber in stoppage), score pills, Period, Match Clock, distance, HR. */
@Composable
fun DataPagePrimary(p: DataPageModel.Primary) {
    Box(Modifier.fillMaxSize().testTag("page:0"), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Markers(p.locked, p.noGps)
            if (p.scoreShown) {
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text(p.homeScoreText ?: "--", color = WearColors.home, fontSize = 22.sp)
                    Text(p.awayScoreText ?: "--", color = WearColors.away, fontSize = 22.sp)
                }
            }
            Text(p.periodLabel, color = WearColors.muted, fontSize = 13.sp)
            Text(p.clockText, color = WearColors.text, fontSize = 34.sp, modifier = Modifier.testTag("clock"))
            p.countDownText?.let { Text(it, color = WearColors.muted, fontSize = 13.sp) }
            p.stoppageText?.let { Text(it, color = WearColors.stoppage, fontSize = 14.sp) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(p.distanceText, color = WearColors.text, fontSize = 14.sp)
                Text("\u2665 " + p.hrText, color = p.hrZoneColor.color, fontSize = 14.sp)
            }
        }
    }
}
/** Data page 1: playing time, speed, max speed, calories. */
@Composable
fun DataPageSecondary(s: DataPageModel.Secondary) {
    Column(
        Modifier.fillMaxSize().testTag("page:1"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Markers(s.locked, s.noGps)
        Text(s.playingTimeLabel, color = WearColors.muted, fontSize = 12.sp)
        Text(s.playingTimeText, color = WearColors.text, fontSize = 26.sp)
        Text("${s.speedText} ${s.speedUnit}", color = WearColors.text, fontSize = 15.sp)
        Text("${s.maxSpeedText} ${s.maxSpeedUnit}", color = WearColors.muted, fontSize = 13.sp)
        Text("${s.caloriesText} ${s.caloriesUnit}", color = WearColors.muted, fontSize = 13.sp)
    }
}
/** The two data pages of PLAYING; [page] is 0 or 1. */
@Composable
fun DataPageScreen(m: DataPageModel, page: Int) {
    if (page == 0) DataPagePrimary(m.primary) else DataPageSecondary(m.secondary)
}
