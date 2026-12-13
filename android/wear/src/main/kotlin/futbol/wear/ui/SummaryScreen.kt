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
import futbol.core.Theme
import futbol.core.present.SummaryModel
/**
 * The Summary score pills use the Value size, not the Score size: with four tile rows below
 * them, Score-size pills would push page 0 past the body on large round screens.
 */
private val SUMMARY_PILL = WearType.value.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.Bold)
/** Drop order of the last variants: Max speed, Calories, Sideline, Elapsed (never Playing Time, distance or HR). */
private val DROP_ORDER = listOf(SummaryModel.RowId.MAX_SPEED, SummaryModel.RowId.CALORIES, SummaryModel.RowId.SIDELINE, SummaryModel.RowId.ELAPSED)
@Composable
private fun Rows(rows: List<SummaryModel.Row>, inline: Boolean) {
    if (inline) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(1.dp)) {
            rows.forEach { StatTile(it.label, it.value, inline = true) }
        }
    } else {
        TileGrid(rows.map { r -> { mod: Modifier -> StatTile(r.label, r.value, mod) } }, gap = 0.dp)
    }
}
@Composable
private fun Header(h: SummaryModel.Header, pill: TextStyle) {
    when (h) {
        is SummaryModel.Header.Scoreboard -> Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ScorePill(h.home, Theme.Role.HOME, pill, vertical = 0.dp)
            ScorePill(h.away, Theme.Role.AWAY, pill, vertical = 0.dp)
        }
        is SummaryModel.Header.FullTime -> Line(h.text, WearType.value, WearColors.text)
        is SummaryModel.Header.ScoreLine -> Line(h.text, WearType.value, WearColors.text)
    }
}
@Composable
private fun Totals(p: SummaryModel.TotalsPage, pill: TextStyle, inline: Boolean, drop: Int) {
    val rows = p.rows.filterNot { it.id in DROP_ORDER.take(drop) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(0.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Header(p.header, pill)
        Rows(rows, inline)
    }
}
@Composable
private fun Period(p: SummaryModel.PeriodPage, inline: Boolean, drop: Int) {
    val rows = p.rows.filterNot { it.id in DROP_ORDER.take(drop) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(3.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Line(p.durationText, WearType.value, WearColors.text)
            p.stoppageText?.let { Line(it, WearType.label, WearColors.stoppage) }
        }
        Rows(rows, inline)
        if (p.playBar != null) FillBar(p.playBar)
        if (p.distanceBar != null) FillBar(p.distanceBar)
    }
}
/** The header title of a Summary page: none on page 0 (its score header is in the body), the Period title otherwise. */
fun summaryTitle(m: SummaryModel, page: Int): String? = (m.pages.getOrNull(page) as? SummaryModel.PeriodPage)?.title
/**
 * Summary: page 0 totals under the score header (pills for a scoreboard), then one page per
 * Period played (its title is the header title) with the duration, the rows as labelled tiles and
 * the play and distance bars. Variants: B the rows inline in one column; then the rows dropped
 * from the end in a fixed order.
 */
@Composable
fun SummaryScreen(m: SummaryModel, page: Int) {
    val p = m.pages.getOrNull(page) ?: m.pages.firstOrNull() ?: return
    Box(Modifier.fillMaxSize().testTag("summary:$page")) {
        when (p) {
            is SummaryModel.TotalsPage -> FitFirst(
                "summary0",
                { Totals(p, SUMMARY_PILL, inline = false, drop = 0) },
                { Totals(p, SUMMARY_PILL, inline = true, drop = 0) },
                { Totals(p, capped(SUMMARY_PILL), inline = true, drop = 1) },
                { Totals(p, capped(SUMMARY_PILL), inline = true, drop = 2) },
                { Totals(p, capped(SUMMARY_PILL), inline = true, drop = 3) },
                { Totals(p, capped(SUMMARY_PILL), inline = true, drop = 4) },
                modifier = Modifier.fillMaxSize(),
            )
            is SummaryModel.PeriodPage -> FitFirst(
                "summary.period",
                { Period(p, inline = false, drop = 0) },
                { Period(p, inline = true, drop = 0) },
                { Period(p, inline = true, drop = 1) },
                { Period(p, inline = true, drop = 2) },
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}
