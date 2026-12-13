package futbol.phone.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import futbol.core.UnitSystem
import futbol.core.present.SummaryModel
import futbol.phone.PhoneApp
import futbol.phone.R
import futbol.phone.health.HealthPermissions
import futbol.phone.store.MatchStore
import java.util.Locale

/** Statute units where the locale uses miles (US, Liberia, Myanmar); metric elsewhere. */
fun localeUnits(locale: Locale = Locale.getDefault()): UnitSystem =
    if (locale.country in setOf("US", "LR", "MM")) UnitSystem.STATUTE else UnitSystem.METRIC

/**
 * One stored Match: summary pages from [SummaryModel.fromRecord] (task 6.4a), route, heat map
 * (6.31 slot) and the Health Connect status row. [onRetry] defaults to the app's writer.
 */
@Composable
fun MatchDetailScreen(
    store: MatchStore,
    id: String,
    onBack: () -> Unit,
    onRetry: ((String) -> Unit)? = null,
) {
    val app = LocalContext.current.applicationContext as? PhoneApp
    val retry: (String) -> Unit = onRetry ?: { app?.healthWriter?.retryPendingAsync(it) }
    val launcher = rememberLauncherForActivityResult(HealthPermissions.requestContract()) { granted ->
        if (HealthPermissions.missing(granted).isEmpty()) retry(id)
    }
    val item = rememberMatch(store, id)
    Column(Modifier.padding(16.dp).verticalScroll(rememberScrollState())) {
        TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
        if (item == null) return@Column
        val (record, status) = item
        Text(scoreText(record), style = MaterialTheme.typography.headlineSmall)
        Text(dateText(record), style = MaterialTheme.typography.bodySmall)
        SourceStatusRow(record, status, onRetry = { retry(id) }, onRequestAccess = { launcher.launch(HealthPermissions.REQUIRED) })
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        val units = localeUnits()
        SummaryModel.fromRecord(record, units, units).pages.forEach { SummaryPage(it) }
        RouteCanvas(record.route)
        HeatMapSection(record)
    }
}

@Composable
private fun SummaryPage(page: SummaryModel.Page) {
    val rows = when (page) {
        is SummaryModel.TotalsPage -> {
            when (val h = page.header) {
                is SummaryModel.Header.Scoreboard -> Text("${h.home} - ${h.away}", style = MaterialTheme.typography.titleMedium)
                is SummaryModel.Header.FullTime -> Text(h.text, style = MaterialTheme.typography.titleMedium)
                is SummaryModel.Header.ScoreLine -> Text(h.text, style = MaterialTheme.typography.titleMedium)
            }
            page.rows
        }
        is SummaryModel.PeriodPage -> {
            Text(
                page.title + "  " + page.durationText + (page.stoppageText?.let { "  $it" } ?: ""),
                style = MaterialTheme.typography.titleSmall,
                modifier = Modifier.padding(top = 8.dp),
            )
            page.rows
        }
    }
    rows.forEach { r ->
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(r.label, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(r.value)
        }
    }
}
