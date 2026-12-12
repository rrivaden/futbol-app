package futbol.wear

import androidx.activity.ComponentActivity
import androidx.wear.ambient.AmbientLifecycleObserver
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Ambient mode for MainActivity over `AmbientLifecycleObserver` (design "Wear OS app", Ambient).
 * [ambient] is true between enter and exit; [ambientTick] counts the ambient updates (about one a
 * minute), which the UI keys the ambient screen's redraw on. Main thread only (the observer's
 * callbacks run on the main executor).
 */
class AmbientController(
    private val activity: ComponentActivity,
    /** The observer needs the Wear OS system library, absent from JVM tests, which pass a fake. */
    private val newObserver: (ComponentActivity, AmbientLifecycleObserver.AmbientLifecycleCallback) -> AmbientLifecycleObserver =
        { a, cb -> AmbientLifecycleObserver(a, cb) },
) : AmbientLifecycleObserver.AmbientLifecycleCallback {
    private val _ambient = MutableStateFlow(false)
    val ambient: StateFlow<Boolean> = _ambient
    private val _tick = MutableStateFlow(0L)
    val ambientTick: StateFlow<Long> = _tick

    private var observer: AmbientLifecycleObserver? = null

    /** Registers the observer on the activity lifecycle; once, from onCreate. */
    fun attach() {
        if (observer != null) return
        observer = newObserver(activity, this).also { activity.lifecycle.addObserver(it) }
    }

    override fun onEnterAmbient(ambientDetails: AmbientLifecycleObserver.AmbientDetails) {
        _ambient.value = true
        _tick.value += 1
    }

    override fun onUpdateAmbient() {
        _tick.value += 1
    }

    override fun onExitAmbient() {
        _ambient.value = false
    }
}
