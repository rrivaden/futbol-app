package futbol.phone.heatmap

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.dp
import futbol.core.heat.HeatMap
import futbol.core.present.Labels
import futbol.core.record.MatchRecord
import futbol.phone.R

/** One selector entry: [key] 0 is the whole Match, otherwise the Period number. */
data class HeatMapOption(val key: Int, val label: String?) {
    val selection: HeatMap.Selection get() = if (key == 0) HeatMap.Selection.Whole else HeatMap.Selection.Period(key)
}

object HeatMapOptions {
    /** "Whole match" (label null: it comes from strings.xml) and the record's Periods in order. */
    fun of(record: MatchRecord): List<HeatMapOption> =
        listOf(HeatMapOption(0, null)) + record.periods.sortedBy { it.period }
            .map { HeatMapOption(it.period, Labels.periodName(it.period, record.settings.numPeriods)) }
}

/**
 * "Whole match" plus the Period names (Requirement 20.3); [selected] is an option key. Labels are
 * exposed as content descriptions, not text, so the detail's summary Period titles stay the only
 * text nodes with those names.
 */
@Composable
fun HeatMapSelector(options: List<HeatMapOption>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    Row(modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        options.forEach { o ->
            FilterChip(
                selected = o.key == selected,
                onClick = { onSelect(o.key) },
                label = {
                    val text = o.label ?: stringResource(R.string.whole_match)
                    Text(text, Modifier.clearAndSetSemantics { contentDescription = text })
                },
                modifier = Modifier.testTag("heatOption:${o.key}"),
            )
        }
    }
}
