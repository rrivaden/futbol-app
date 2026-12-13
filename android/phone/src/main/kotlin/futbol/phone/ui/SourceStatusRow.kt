package futbol.phone.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import futbol.core.Strings
import futbol.core.record.MatchRecord
import futbol.phone.R

/** Short status text, shared by the list chip and the detail row. */
@Composable
fun healthStatusText(status: HealthStatus): String = when (status) {
    HealthStatus.Written -> stringResource(R.string.health_written)
    HealthStatus.Pending -> stringResource(R.string.health_pending)
    HealthStatus.PermissionNeeded -> Strings.text("HealthAccessNeeded")
    HealthStatus.NotInHealthConnect -> Strings.text("NotInHealthConnect")
}

/** The list chip (task 6.4). */
@Composable
fun HealthChip(status: HealthStatus) {
    SuggestionChip(onClick = {}, enabled = false, label = { Text(healthStatusText(status)) }, modifier = Modifier.testTag("healthChip"))
}

/**
 * Where the Match came from and its Health Connect status (detail screen): written; pending with
 * Retry; permission needed with the request button; not in Health Connect for imports (no Retry).
 */
@Composable
fun SourceStatusRow(
    record: MatchRecord,
    state: HealthStatus,
    onRetry: () -> Unit,
    onRequestAccess: () -> Unit = {},
) {
    Column(Modifier.fillMaxWidth()) {
        if (record.importRef != null) {
            Text(Strings.text("ImportedFromGarmin"), style = MaterialTheme.typography.labelMedium)
        }
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(healthStatusText(state), Modifier.testTag("healthStatus"))
            when (state) {
                HealthStatus.Pending -> OutlinedButton(onClick = onRetry) { Text(Strings.text("Retry")) }
                HealthStatus.PermissionNeeded -> OutlinedButton(onClick = onRequestAccess) {
                    Text(stringResource(R.string.health_request_access))
                }
                HealthStatus.Written, HealthStatus.NotInHealthConnect -> Unit
            }
        }
    }
}
