package futbol.phone.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import futbol.core.Strings
import futbol.phone.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** Settings pushed to the watch (task 6.30, plan D9). Refreshes from the Data Layer while resumed. */
@Composable
fun SettingsScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val sync = remember { SettingsWiring.sync(context) }
    var state by remember { mutableStateOf<SettingsSync.State?>(null) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(sync) {
        state = withContext(Dispatchers.IO) { sync.state() }
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                state = withContext(Dispatchers.IO) { sync.refresh() }
                delay(REFRESH_MS)
            }
        }
    }
    val s = state ?: return
    SettingsContent(s, onEdit = { key, value ->
        sync.edit(key, value)
        state = sync.state()
    }, onBack = onBack)
}

private const val REFRESH_MS = 5_000L

/** Stateless body of [SettingsScreen], also used by the screenshot tests. */
@Composable
fun SettingsContent(state: SettingsSync.State, onEdit: (String, Any?) -> Unit, onBack: () -> Unit) {
    var picking by rememberSaveable { mutableStateOf<String?>(null) }
    // Surface sets the content colour; the app root has none (text would be black on black).
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp)) {
            TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
            Text(Strings.text("Settings"), style = MaterialTheme.typography.headlineSmall)
            if (state.notConnected) {
                Text(
                    Strings.text("WatchNotConnected"),
                    color = MaterialTheme.colorScheme.error,
                    modifier = Modifier.padding(vertical = 8.dp).testTag("notConnected"),
                )
            }
            for (row in SettingsUiModel.rows(state.values)) {
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 56.dp).testTag("row:" + row.key).clickable {
                        if (row.toggle != null) onEdit(row.key, !row.toggle) else picking = row.key
                    },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(row.label, Modifier.weight(1f))
                    if (row.toggle != null) {
                        Switch(checked = row.toggle, onCheckedChange = { onEdit(row.key, it) })
                    } else {
                        Text(row.value.orEmpty(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                HorizontalDivider()
            }
        }
    }
    val key = picking ?: return
    val choices = SettingsUiModel.choices(key, state.values)
    val label = SettingsUiModel.rows(state.values).first { it.key == key }.label
    AlertDialog(
        onDismissRequest = { picking = null },
        title = { Text(label) },
        text = {
            LazyColumn(Modifier.heightIn(max = 360.dp)) {
                items(choices) { c ->
                    Text(
                        c.label,
                        Modifier.fillMaxWidth().clickable { picking = null; onEdit(key, c.value) }.padding(vertical = 12.dp),
                    )
                }
            }
        },
        confirmButton = { TextButton(onClick = { picking = null }) { Text(stringResource(R.string.cancel)) } },
    )
}
