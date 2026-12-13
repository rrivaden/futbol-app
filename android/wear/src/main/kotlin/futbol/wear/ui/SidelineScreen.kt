package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import futbol.core.present.SidelineModel
private val panelShape = RoundedCornerShape(14.dp)
@Composable
private fun PanelLabel(icon: WearIcon?, label: String, align: Alignment.Horizontal) {
    Column(horizontalAlignment = align, verticalArrangement = Arrangement.spacedBy(1.dp)) {
        icon?.let { Glyph(it, WearColors.text, 20.dp) }
        Line(label, WearType.body, WearColors.text)
    }
}
@Composable
private fun TopRow(m: SidelineModel, left: Dp, right: Dp, icons: Boolean, round: Boolean) {
    // On round screens the labels sit in the lower-inner part of each panel, inside the circle.
    val inner = if (round) 10.dp else 0.dp
    Row {
        Box(Modifier.width(left).padding(start = 6.dp, end = inner + 6.dp, bottom = 8.dp), contentAlignment = if (round) Alignment.BottomEnd else Alignment.Center) {
            PanelLabel(if (icons) WearIcon.PLAY else null, m.resumeLabel, if (round) Alignment.End else Alignment.CenterHorizontally)
        }
        Box(Modifier.width(right).padding(start = inner + 6.dp, end = 6.dp, bottom = 8.dp), contentAlignment = if (round) Alignment.BottomStart else Alignment.Center) {
            PanelLabel(if (icons) WearIcon.STOP else null, m.stopLabel, if (round) Alignment.Start else Alignment.CenterHorizontally)
        }
    }
}
@Composable
private fun Bottom(m: SidelineModel, clock: TextStyle) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Line(m.clockText, clock, WearColors.text)
            m.stoppageText?.let { Line(it, WearType.label, WearColors.stoppage) }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            Glyph(WearIcon.WHISTLE, WearColors.text, 16.dp)
            Line(m.endHalfLabel, WearType.body, WearColors.text)
        }
    }
}
/**
 * Sideline (PAUSED) screen. Its regions match `InputPolicy.onTap` on the `content` box: top-left
 * Resume, top-right Stop, bottom half End half (confirmed first). The panels meet at the
 * content-box splits of [LocalContentBox] ("Region lines"), not at the middle of the body. The
 * taps come from the root detector; the panels only show the regions.
 */
@Composable
fun SidelineScreen(m: SidelineModel) {
    val box = LocalContentBox.current
    val round = LocalConfiguration.current.isScreenRound
    val d = LocalDensity.current
    val sx = with(d) { box.splitXInBody.coerceAtLeast(0).toDp() }
    val sy = with(d) { box.splitYInBody.coerceAtLeast(0).toDp() }
    val bw = with(d) { box.bodyWidthPx.toDp() }
    val bh = with(d) { box.bodyHeightPx.toDp() }
    val resumeFill = WearColors.accent.copy(alpha = 0.25f).compositeOver(WearColors.bg)
    val stopFill = WearColors.bad.copy(alpha = 0.35f).compositeOver(WearColors.bg)
    Box(Modifier.fillMaxSize().testTag("screen:PAUSED")) {
        Panel(Modifier.size(sx, sy), resumeFill, WearColors.accent, 2.dp)
        Panel(Modifier.offset(x = sx).size(bw - sx, sy), stopFill, WearColors.badText, 2.dp)
        Panel(Modifier.offset(y = sy).size(bw, bh - sy), Color.Transparent, WearColors.muted, 1.5.dp)
        FitFirst(
            "sideline.top",
            { TopRow(m, sx, bw - sx, icons = true, round = round) },
            { TopRow(m, sx, bw - sx, icons = false, round = round) },
            modifier = Modifier.size(bw, sy).padding(vertical = 4.dp),
            alignment = if (round) Alignment.BottomCenter else Alignment.Center,
        )
        FitFirst(
            "sideline.bottom",
            { Bottom(m, WearType.sidelineClock) },
            { Bottom(m, capped(WearType.sidelineClock.resized(WearType.sidelineClock.fontSize * 0.8f))) },
            modifier = Modifier.offset(y = sy).size(bw, bh - sy).padding(6.dp),
        )
    }
}
/** A region frame inset 4 dp from its region edges: [fill] and a [stroke] border, radius 14 dp. */
@Composable
private fun Panel(modifier: Modifier, fill: Color, stroke: Color, width: Dp) {
    Box(modifier.padding(4.dp).background(fill, panelShape).border(width, stroke, panelShape))
}
