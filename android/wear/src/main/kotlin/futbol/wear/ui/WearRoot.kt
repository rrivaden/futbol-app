package futbol.wear.ui

import android.view.KeyEvent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.wear.compose.material3.Text
import futbol.wear.ScreenState

/**
 * What the UI may call; MatchService implements it (MainActivity passes the bound service).
 * [intent] runs a Core intent on the main thread.
 */
interface WearActions {
    fun intent(block: (futbol.core.MatchController) -> Unit)
    /** The Start gate the PreMatch UI awaits before [startMatch]. */
    val gate: futbol.wear.StartGate
    /** MatchService.startMatch: foreground + onButton; false leaves PreMatch ("Can't start"). */
    fun startMatch(): Boolean
    fun requestPermissions()
    fun finish()
}

/**
 * State router (task 5.5 replaces this placeholder with the screens, Input, ActionBar and
 * overlays). [state] is null until MainActivity has bound MatchService.
 */
@Composable
fun WearRoot(state: ScreenState?, ambient: Boolean, @Suppress("UNUSED_PARAMETER") actions: WearActions) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(if (ambient) "" else state?.view?.state?.name ?: "")
    }
}

/** Hardware keys forwarded by MainActivity (task 5.5: STEM_1, unmapped-key consumption). */
@Suppress("UNUSED_PARAMETER")
fun onWearKey(state: ScreenState?, actions: WearActions, keyCode: Int, event: KeyEvent): Boolean = false
