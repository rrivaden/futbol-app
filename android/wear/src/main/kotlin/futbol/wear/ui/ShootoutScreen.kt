package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import futbol.core.present.ShootoutModel
@Composable
private fun ScoreQuadrant(label: String, score: String, colour: Color, style: TextStyle, hint: Boolean, winner: Boolean, inline: Boolean) {
    val labelRow: @Composable () -> Unit = {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            Line(label, WearType.label, colour)
            if (hint) Glyph(WearIcon.CHECK, WearColors.muted, 12.dp)
        }
    }
    val scoreRow: @Composable () -> Unit = {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            Box(Modifier.height(lineHeight(style)), contentAlignment = Alignment.Center) { Line(score, style, colour) }
            if (winner) Glyph(WearIcon.TROPHY, colour, 18.dp, Modifier.testTag("decided"))
        }
    }
    if (inline) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) { labelRow(); scoreRow() }
    } else {
        // The score on top, the team label under it near the divider, clear of the curved header.
        Column(horizontalAlignment = Alignment.CenterHorizontally) { scoreRow(); labelRow() }
    }
}
@Composable
private fun MarksQuadrant(marks: ShootoutModel.Marks, hint: Boolean) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(1.dp)) {
            marks.hiddenText?.let { Line(it, WearType.label, WearColors.muted) }
            marks.kicks.forEach { KickMark(it) }
        }
        if (hint) Glyph(WearIcon.CLOSE, WearColors.muted, 12.dp)
    }
}
/** Two boxes whose widths come from the content-box split, so their inner edge is the tap line. */
@Composable
private fun SplitRow(left: Dp, right: Dp, a: @Composable () -> Unit, b: @Composable () -> Unit, align: Alignment) {
    Row {
        Box(Modifier.width(left), contentAlignment = align) { a() }
        Box(Modifier.width(right), contentAlignment = align) { b() }
    }
}
/** The winner of a decided Shootout by score: true Home, false Away, null when not decided or level. */
private fun winner(m: ShootoutModel): Boolean? {
    if (!m.decided) return null
    val h = m.homeScoreText.toIntOrNull() ?: return null
    val a = m.awayScoreText.toIntOrNull() ?: return null
    return if (h == a) null else h > a
}
/**
 * Shootout: the four tap regions of `InputPolicy.onTap` (left Home, right Away; top scored,
 * bottom missed) with 1 dp DIM dividers on the content-box splits. Top: team label and Shootout
 * score in the team colour with a scored hint; bottom: the Kick marks by shape with a missed
 * hint; the match score with a ball at the bottom centre. Variants: B without hints; C smaller scores.
 */
@Composable
fun ShootoutScreen(m: ShootoutModel) {
    val box = LocalContentBox.current
    val d = LocalDensity.current
    val sx = with(d) { box.splitXInBody.coerceAtLeast(0).toDp() }
    val sy = with(d) { box.splitYInBody.coerceAtLeast(0).toDp() }
    val bw = with(d) { box.bodyWidthPx.toDp() }
    val bh = with(d) { box.bodyHeightPx.toDp() }
    val win = winner(m)
    Box(Modifier.fillMaxSize().testTag("screen:SHOOTOUT")) {
        Box(Modifier.offset(x = sx).padding(vertical = 10.dp).width(1.dp).height(bh - 20.dp).background(WearColors.dim))
        Box(Modifier.offset(y = sy).padding(horizontal = 10.dp).width(bw - 20.dp).height(1.dp).background(WearColors.dim))
        fun top(style: TextStyle, hint: Boolean, inline: Boolean = false): @Composable () -> Unit = {
            SplitRow(
                sx, bw - sx,
                { ScoreQuadrant(m.homeLabel, m.homeScoreText, WearColors.home, style, hint, win == true, inline) },
                { ScoreQuadrant(m.awayLabel, m.awayScoreText, WearColors.away, style, hint, win == false, inline) },
                Alignment.BottomCenter,
            )
        }
        fun bottom(hint: Boolean): @Composable () -> Unit = {
            SplitRow(sx, bw - sx, { MarksQuadrant(m.home, hint) }, { MarksQuadrant(m.away, hint) }, Alignment.TopCenter)
        }
        FitFirst(
            "shootout.top",
            top(WearType.hero, true),
            top(WearType.hero, false),
            top(capped(WearType.heroSmall), false),
            top(capped(WearType.heroSmall), false, inline = true),
            modifier = Modifier.size(bw, sy),
            alignment = Alignment.BottomCenter,
        )
        FitFirst(
            "shootout.bottom",
            bottom(true),
            bottom(false),
            modifier = Modifier.offset(y = sy).size(bw, bh - sy).padding(top = 4.dp),
            alignment = Alignment.TopCenter,
        )
        m.matchScoreText?.let { score ->
            Row(
                Modifier.align(Alignment.BottomCenter).background(WearColors.bg).padding(horizontal = 4.dp, vertical = 1.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                Glyph(WearIcon.BALL, WearColors.muted, 13.dp)
                Line(score, WearType.label, WearColors.text)
            }
        }
    }
}
