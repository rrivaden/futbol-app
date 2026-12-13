package futbol.phone.settings
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import futbol.phone.R
/** Slot from task 6.1; task 6.30 replaces the body (settings pushed to the watch). */
@Composable
fun SettingsScreen(onBack: () -> Unit) {
    TextButton(onClick = onBack, modifier = Modifier.padding(16.dp)) { Text(stringResource(R.string.back)) }
}
