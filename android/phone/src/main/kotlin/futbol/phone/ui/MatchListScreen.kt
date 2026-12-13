package futbol.phone.ui
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import futbol.phone.R
import futbol.phone.health.HealthRetryEffect
import futbol.phone.store.MatchStore
/** Stub from task 6.1 (signature used by AppNav); task 6.4 replaces the body. */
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
    val changes by store.changes.collectAsStateWithLifecycle()
    val ids = remember(changes) { store.listIds() }
    Column(Modifier.padding(16.dp)) {
        ImportEntry(onImported = onOpen)
        TextButton(onClick = onSettings) { Text(stringResource(R.string.settings)) }
        TextButton(onClick = onLive) { Text(stringResource(R.string.live)) }
        TextButton(onClick = onPrivacy) { Text(stringResource(R.string.privacy)) }
        ids.forEach { id -> TextButton(onClick = { onOpen(id) }) { Text(id.take(8)) } }
    }
}
