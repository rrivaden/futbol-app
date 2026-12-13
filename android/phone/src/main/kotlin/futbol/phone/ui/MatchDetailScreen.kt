package futbol.phone.ui
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import futbol.phone.R
import futbol.phone.store.MatchStore
/** Stub from task 6.1 (signature used by AppNav); task 6.4 replaces the body. */
@Composable
fun MatchDetailScreen(store: MatchStore, id: String, onBack: () -> Unit) {
    val record = remember(id) { store.get(id) }
    Column(Modifier.padding(16.dp)) {
        TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
        if (record != null) HeatMapSection(record)
    }
}
