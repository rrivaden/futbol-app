package futbol.phone.live

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import futbol.core.TimeSource
import futbol.core.live.LiveViewModel
import futbol.phone.PhoneApp
import futbol.phone.R
import kotlinx.coroutines.delay

/**
 * Read-only live match view (task 6.30, plan D10): while the screen is resumed it holds the lease
 * (`open` at once and every 10 s) and listens for statuses; on leaving RESUMED it sends `close`.
 */
@Composable
fun LiveScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    var model by remember { mutableStateOf(futbol.core.live.LiveView.present(null, 0)) }
    val client = remember {
        val app = context.applicationContext as PhoneApp
        val time = object : TimeSource {
            override fun nowMs(): Long = android.os.SystemClock.elapsedRealtime()
            override fun epochMs(): Long = System.currentTimeMillis()
        }
        lateinit var c: LiveClient
        c = LiveClient(WearableLivePort(app, app.log), time, app.log, onChange = { model = c.view() })
        c
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(client) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            client.start()
            try {
                while (true) {
                    client.tick()
                    model = client.view()
                    delay(TICK_MS)
                }
            } finally {
                client.stop()
            }
        }
    }
    LiveContent(model, onBack)
}

private const val TICK_MS = 1_000L

/** Stateless body of [LiveScreen], also used by the screenshot tests. */
@Composable
fun LiveContent(m: LiveViewModel, onBack: () -> Unit) {
    // Surface sets the content colour; the app root has none (text would be black on black).
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth()) { TextButton(onClick = onBack) { Text(stringResource(R.string.back)) } }
            m.notConnectedText?.let {
                Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(8.dp).testTag("notConnected"))
            }
            Text(m.periodLabel, style = MaterialTheme.typography.titleLarge, modifier = Modifier.testTag("period"))
            Text(m.clockText, style = MaterialTheme.typography.displayLarge, modifier = Modifier.testTag("clock"))
            m.stoppageText?.let { Text(it, style = MaterialTheme.typography.titleMedium, modifier = Modifier.testTag("stoppage")) }
            if (m.homeScoreText != null && m.awayScoreText != null) {
                Text("${m.homeScoreText} - ${m.awayScoreText}", style = MaterialTheme.typography.displaySmall,
                    modifier = Modifier.padding(top = 8.dp).testTag("score"))
            }
            Text(m.pitchText, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 8.dp))
            Row(Modifier.fillMaxWidth().padding(top = 16.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
                Text(Strings.text("SumPlay") + " " + m.playingTimeText)
                Text(m.distanceText)
                Text(m.hrText)
            }
        }
    }
}
