package futbol.wear.hooks

import androidx.activity.ComponentActivity
import futbol.wear.AmbientController
import kotlinx.coroutines.flow.StateFlow

/**
 * Ambient mode for MainActivity (task 5.4: [AmbientController] over `AmbientLifecycleObserver`).
 * The UI reads [ambient] and [ambientTick] (one per ambient update) and draws
 * `ui.AmbientScreen` from the `AmbientModel` while ambient.
 */
class AmbientHook(activity: ComponentActivity) {
    private val controller = AmbientController(activity)
    val ambient: StateFlow<Boolean> get() = controller.ambient
    val ambientTick: StateFlow<Long> get() = controller.ambientTick

    /** Called once from MainActivity.onCreate. */
    fun attach() = controller.attach()
}
