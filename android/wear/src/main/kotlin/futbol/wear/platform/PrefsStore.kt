package futbol.wear.platform

import android.content.Context
import android.content.SharedPreferences
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.Stored

/**
 * [KeyValueStore] over `SharedPreferences("futbol")` (phase 5 plan §3, Requirement 6.2).
 * `Stored.Int/Long/Bool/Double/Text` map to `putInt/putLong/putBoolean/putFloat/putString`
 * (a Double is kept as a Float, as the plan maps it; no Core setting uses Double). A stored
 * value of an unsupported type (string set) reads as absent; a read that throws reads as absent.
 * The Core keeps the wrong-type and range rules. [set] returns the `commit()` result, so a
 * false gives "Not saved".
 */
class PrefsStore(private val prefs: SharedPreferences, private val log: Logger) : KeyValueStore {

    override fun get(key: String): Stored? {
        MainThread.check("KeyValueStore.get")
        val v = try {
            prefs.all[key]
        } catch (t: Throwable) {
            log.w(TAG, "read $key failed: ${t.javaClass.simpleName}")
            return null
        }
        return when (v) {
            null -> null
            is Int -> Stored.Int(v)
            is Long -> Stored.Long(v)
            is Boolean -> Stored.Bool(v)
            is Float -> Stored.Double(v.toDouble())
            is String -> Stored.Text(v)
            else -> { log.d(TAG, "$key has unsupported type ${v.javaClass.simpleName}"); null }
        }
    }

    override fun set(key: String, value: Stored): Boolean {
        MainThread.check("KeyValueStore.set")
        return try {
            val e = prefs.edit()
            when (value) {
                is Stored.Int -> e.putInt(key, value.value)
                is Stored.Long -> e.putLong(key, value.value)
                is Stored.Bool -> e.putBoolean(key, value.value)
                is Stored.Double -> e.putFloat(key, value.value.toFloat())
                is Stored.Text -> e.putString(key, value.value)
            }
            e.commit().also { if (!it) log.w(TAG, "commit $key returned false") }
        } catch (t: Throwable) {
            log.w(TAG, "write $key failed: ${t.javaClass.simpleName}")
            false
        }
    }

    companion object {
        const val NAME = "futbol"
        private const val TAG = "PrefsStore"
        fun of(context: Context, log: Logger): PrefsStore =
            PrefsStore(context.getSharedPreferences(NAME, Context.MODE_PRIVATE), log)
    }
}
