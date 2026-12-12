package futbol.wear.platform

import android.os.Looper

/**
 * The Core runs on the main thread only (design "Threading and the tick"). Every Core-facing
 * adapter and every MatchService entry point calls [check]. MatchService turns it on for
 * debuggable builds; release builds skip the check.
 */
object MainThread {
    @Volatile var enabled: Boolean = true

    fun check(what: String) {
        if (enabled) {
            check(Looper.myLooper() == Looper.getMainLooper()) {
                "$what called off the main thread (${Thread.currentThread().name})"
            }
        }
    }
}
