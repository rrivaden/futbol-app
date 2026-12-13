package futbol.wear.ui
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import futbol.core.Periods
import futbol.core.Strings
import futbol.core.Theme
import futbol.core.present.BreakModel
private val SCORE_PAIR = Regex("^\\d+-\\d+$")
/** The header title colour of a Break: STOPPAGE for half-time and ET half-time Breaks, TEXT otherwise. */
fun breakTitleColor(m: BreakModel) = when (m.kind) {
    Periods.BreakKind.BREAK_HALF_TIME, Periods.BreakKind.BREAK_ET_HALF_TIME -> WearColors.stoppage
    else -> WearColors.text
}
private class Tile(val label: String, val value: String, val icon: WearIcon? = null)
/** The stat tiles that have values, in the design order, minus the [drop] labels. */
private fun tiles(m: BreakModel, drop: Int): List<Tile> {
    val all = listOfNotNull(
        m.distanceText?.let { Tile(Strings.text("SumDist"), it) },
        m.playingTimeText?.let { Tile(Strings.text("SumPlay"), it) },
        m.avgHrText?.let { Tile(m.avgLabel, it, WearIcon.HEART) },
        m.sidelineText?.let { Tile(Strings.text("Sideline"), it) },
    )
    // Drop order of variant C: the Sideline tile first, then the Dist tile.
    var out = all
    if (drop >= 1) out = out.filterNot { it.label == Strings.text("Sideline") }
    if (drop >= 2) out = out.filterNot { it.label == Strings.text("SumDist") }
    return out
}
@Composable
private fun Tiles(m: BreakModel, inline: Boolean, drop: Int) {
    val t = tiles(m, drop)
    if (t.isEmpty()) return
    TileGrid(t.map { tile -> { mod: Modifier -> StatTile(tile.label, tile.value, mod, tile.icon, inline) } })
}
@Composable
private fun Head(m: BreakModel, hero: TextStyle, pill: TextStyle) {
    val score = m.scoreText
    if (m.kind == Periods.BreakKind.BREAK_FULL_TIME) {
        if (score != null && SCORE_PAIR.matches(score)) {
            val (h, a) = score.split('-')
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                ScorePill(h, Theme.Role.HOME, pill, minWidth = 54.dp)
                ScorePill(a, Theme.Role.AWAY, pill, minWidth = 54.dp)
            }
        } else if (score != null) {
            Line(score, WearType.value, WearColors.text)
        }
        m.durationText?.let { Line(it, WearType.value, WearColors.muted) }
    } else {
        m.durationText?.let { FitText(it, hero, WearColors.text, Modifier.fillMaxWidth()) }
    }
}
/**
 * Half time, ET half time and Full Time (the Break title is the header title): the Break
 * duration as the hero, or on FULL TIME the final score as two pills, then the finished Period's
 * stats as labelled tiles. The next Period name is the Action_Bar label. Variants: B tiles with
 * the label inline; C without the Sideline tile, then without the Dist tile, capped hero.
 */
@Composable
fun BreakScreen(m: BreakModel) {
    Box(Modifier.fillMaxSize().testTag("screen:BREAK")) {
        FitFirst(
            "break",
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Head(m, WearType.heroSmall, WearType.fullTimePill)
                    Tiles(m, inline = false, drop = 0)
                }
            },
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(3.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Head(m, WearType.heroSmall, WearType.fullTimePill)
                    Tiles(m, inline = true, drop = 0)
                }
            },
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Head(m, capped(WearType.heroSmall), capped(WearType.fullTimePill))
                    Tiles(m, inline = true, drop = 1)
                }
            },
            {
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Head(m, capped(WearType.heroSmall), capped(WearType.fullTimePill))
                    Tiles(m, inline = true, drop = 2)
                }
            },
            modifier = Modifier.fillMaxSize(),
        )
    }
}
