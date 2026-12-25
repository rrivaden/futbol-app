package futbol.phone.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import futbol.core.Format
import futbol.core.Strings
import futbol.core.record.MatchRecord
import futbol.phone.R
import futbol.phone.health.HealthRetryEffect
import futbol.phone.store.MatchStore
import java.text.DateFormat
import java.util.Date

/** Score line of a stored Match: "2-1", "2-2 (4-3 pen)", "Pens 4-3", or "Full time" with the score off. */
fun scoreText(r: MatchRecord): String =
    Format.scoreLine(r.score?.home, r.score?.away, r.shootout?.home, r.shootout?.away) ?: Strings.text("FullTime")

/** Playing Time of the whole Match as the Summary's Play row shows it: "Play 83:00" (Requirement 10.1). */
fun playText(r: MatchRecord): String = Strings.text("SumPlay") + " " + Format.mmss(r.totals.playingMs)

/** The list row's first line: score line and Playing Time, "2-1 · Play 83:00" (Requirement 10.1). */
fun rowText(r: MatchRecord): String = scoreText(r) + " \u00b7 " + playText(r)

fun dateText(r: MatchRecord): String =
    DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(r.startEpochMs))

/** Stored Matches, newest first, with score line and Playing Time, date and Health Connect chip; delete with confirm (list only). */
@Composable
fun MatchListScreen(
    store: MatchStore,
    onOpen: (String) -> Unit,
    onSettings: () -> Unit,
    onLive: () -> Unit,
    onPrivacy: () -> Unit,
) {
    // Foreground retry of owed Health Connect writes (plan D6, task 6.3); 6.4 keeps this call.
    HealthRetryEffect()
    val items = rememberMatchList(store)
    var confirm by rememberSaveable { mutableStateOf<String?>(null) }
    Column(Modifier.padding(16.dp)) {
        Row {
            TextButton(onClick = onSettings) { Text(stringResource(R.string.settings)) }
            TextButton(onClick = onLive) { Text(stringResource(R.string.live)) }
            TextButton(onClick = onPrivacy) { Text(stringResource(R.string.privacy)) }
        }
        ImportEntry(onImported = onOpen)
        if (items.isEmpty()) Text(stringResource(R.string.no_matches), Modifier.padding(vertical = 24.dp))
        LazyColumn(Modifier.testTag("matchList")) {
            items(items, key = { it.first.id }) { (r, status) ->
                Row(
                    Modifier.fillMaxWidth().clickable { onOpen(r.id) }.padding(vertical = 8.dp).testTag("match:" + r.id),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(rowText(r), style = MaterialTheme.typography.titleMedium)
                        Text(dateText(r), style = MaterialTheme.typography.bodySmall)
                        // An imported Match is never written to Health Connect (Requirement 21.6):
                        // it shows only the Garmin marker, no Health Connect chip.
                        if (r.importRef != null) {
                            Text(Strings.text("ImportedFromGarmin"), style = MaterialTheme.typography.labelSmall)
                        } else {
                            HealthChip(status)
                        }
                    }
                    TextButton(onClick = { confirm = r.id }, Modifier.testTag("delete:" + r.id)) { Text(stringResource(R.string.delete)) }
                }
                HorizontalDivider()
            }
        }
    }
    val id = confirm
    if (id != null) {
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(stringResource(R.string.delete_confirm_title)) },
            text = { Text(stringResource(R.string.delete_confirm_text)) },
            confirmButton = {
                TextButton(onClick = { store.delete(id); confirm = null }, Modifier.testTag("confirmDelete")) {
                    Text(stringResource(R.string.delete))
                }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
