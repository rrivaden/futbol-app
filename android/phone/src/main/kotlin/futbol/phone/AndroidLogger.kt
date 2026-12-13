package futbol.phone
import android.util.Log
import futbol.core.Logger
/**
 * [Logger] over android.util.Log, tag `Futbol.<tag>` (plan D13). Callers log sizes, the first 8
 * chars of ids, seq numbers, rule names and exception class names only (Requirement 15.4).
 */
object AndroidLogger : Logger {
    private fun t(tag: String) = "Futbol.$tag"
    override fun e(tag: String, msg: String) { Log.e(t(tag), msg) }
    override fun w(tag: String, msg: String) { Log.w(t(tag), msg) }
    override fun i(tag: String, msg: String) { Log.i(t(tag), msg) }
    override fun d(tag: String, msg: String) { Log.d(t(tag), msg) }
}
