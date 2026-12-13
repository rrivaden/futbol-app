package futbol.phone.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.unit.dp
import futbol.core.Strings
import futbol.core.heat.HeatMapModel
import futbol.core.record.MatchRecord
import futbol.phone.heatmap.HeatMapCache
import futbol.phone.heatmap.HeatMapCanvas
import futbol.phone.heatmap.HeatMapOptions
import futbol.phone.heatmap.HeatMapSelector

/**
 * Heat_Map section of the detail (task 6.31, Requirement 20): selector "Whole match" plus the
 * Period names, the grid on a pitch outline, or "No route" when the selection has no points.
 * Works for synced and imported Matches alike. The model is computed off the main thread once
 * per record and selection ([HeatMapCache]).
 *
 * The placeholder's text semantics are replaced by a content description, so tests that look
 * for the route section's own "No route" text still find exactly one node.
 */
@Composable
fun HeatMapSection(record: MatchRecord, cache: HeatMapCache = HeatMapCache.Shared) {
    val options = remember(record) { HeatMapOptions.of(record) }
    var selected by rememberSaveable(record.id) { mutableIntStateOf(0) }
    if (options.none { it.key == selected }) selected = 0
    val selection = options.first { it.key == selected }.selection
    val model by produceState(cache.peek(record, selection), record, selection) {
        value = cache.peek(record, selection)
        value = cache.get(record, selection)
    }
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp).testTag("heatMapSection")) {
        HeatMapSelector(options, selected, onSelect = { selected = it })
        Box(Modifier.fillMaxWidth().padding(top = 8.dp), contentAlignment = Alignment.Center) {
            when (val m = model) {
                is HeatMapModel.Grid -> HeatMapCanvas(m)
                HeatMapModel.NoRoute -> Box(Modifier.fillMaxWidth().aspectRatio(1.4f), contentAlignment = Alignment.Center) {
                    val text = Strings.text("NoRoute")
                    Text(
                        text,
                        Modifier.clearAndSetSemantics { testTag = "heatNoRoute"; contentDescription = text },
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                null -> Box(Modifier.fillMaxWidth().aspectRatio(1.4f).testTag("heatLoading"))
            }
        }
    }
}
