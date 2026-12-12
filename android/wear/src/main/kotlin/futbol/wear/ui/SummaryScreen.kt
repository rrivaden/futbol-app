package futbol.wear.ui
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import futbol.core.present.SummaryModel
@Composable
private fun SummaryRow(r: SummaryModel.Row) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(r.value, color = WearColors.text, fontSize = 13.sp)
        Text(r.label, color = WearColors.muted, fontSize = 10.sp)
    }
}
@Composable
private fun Bar(fill: Double?) {
    Box(Modifier.fillMaxWidth(0.6f).height(4.dp).background(WearColors.dim)) {
        if (fill != null) Box(Modifier.fillMaxWidth(fill.toFloat().coerceIn(0f, 1f)).height(4.dp).background(WearColors.accent))
    }
}
/** Summary: page 0 totals with the score header, then one page per Period played. */
@Composable
fun SummaryScreen(m: SummaryModel, page: Int) {
    val p = m.pages.getOrNull(page) ?: m.pages.firstOrNull() ?: return
    Column(
        Modifier.fillMaxSize().testTag("summary:$page"),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        when (p) {
            is SummaryModel.TotalsPage -> {
                when (val h = p.header) {
                    is SummaryModel.Header.Scoreboard -> Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(h.home, color = WearColors.home, fontSize = 18.sp)
                        Text(h.away, color = WearColors.away, fontSize = 18.sp)
                    }
                    is SummaryModel.Header.FullTime -> Text(h.text, color = WearColors.text, fontSize = 15.sp)
                    is SummaryModel.Header.ScoreLine -> Text(h.text, color = WearColors.text, fontSize = 15.sp)
                }
                p.rows.forEach { SummaryRow(it) }
            }
            is SummaryModel.PeriodPage -> {
                Text(p.title, color = WearColors.text, fontSize = 15.sp)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(p.durationText, color = WearColors.muted, fontSize = 12.sp)
                    p.stoppageText?.let { Text(it, color = WearColors.stoppage, fontSize = 12.sp) }
                }
                p.rows.forEach { SummaryRow(it) }
                Bar(p.playBar)
                Bar(p.distanceBar)
            }
        }
    }
}
