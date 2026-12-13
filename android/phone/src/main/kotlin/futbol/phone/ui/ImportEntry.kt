package futbol.phone.ui

import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import futbol.phone.PhoneApp
import futbol.phone.R
import futbol.phone.fit.FitImporter
import futbol.phone.fit.ImportResult
import futbol.phone.fit.UriFitSource
import kotlinx.coroutines.launch

/**
 * "Import FIT file" (task 6.32, plan D11, Requirement 21.1): `ACTION_OPEN_DOCUMENT` for any type,
 * no persisted permission and no storage permission. A success opens the Match; "Not a Futbol
 * activity" and "Import failed" are toasts. Without a [PhoneApp] (Robolectric screens under a
 * plain Application) the button shows but there is nothing to import into.
 */
@Composable
fun ImportEntry(onImported: (String) -> Unit) {
    val context = LocalContext.current
    val app = context.applicationContext as? PhoneApp
    val importer = remember(app) { app?.let { FitImporter(it.store, it.log) } }
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null || importer == null) return@rememberLauncherForActivityResult
        busy = true
        scope.launch {
            val result = importer.import(UriFitSource(context.contentResolver, uri))
            busy = false
            result.toastText()?.let { Toast.makeText(context, it, Toast.LENGTH_SHORT).show() }
            if (result is ImportResult.Imported) onImported(result.id)
        }
    }
    OutlinedButton(
        onClick = { if (importer != null) launcher.launch(arrayOf("*/*")) },
        enabled = !busy,
        modifier = Modifier.testTag("importFit"),
    ) { Text(stringResource(R.string.import_fit)) }
}
