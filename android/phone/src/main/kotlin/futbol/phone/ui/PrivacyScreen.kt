package futbol.phone.ui
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import futbol.phone.R
/** Privacy policy (plan D8): the six write permissions and no network use. Task 6.4 owns this file. */
@Composable
fun PrivacyScreen(onBack: () -> Unit) {
    Column(Modifier.padding(16.dp)) {
        TextButton(onClick = onBack) { Text(stringResource(R.string.back)) }
        Text(stringResource(R.string.privacy_text))
    }
}
