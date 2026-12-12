package futbol.wear.platform

import android.os.SystemClock
import futbol.core.TimeSource

/** `nowMs` is elapsedRealtime (includes sleep, survives process death); `epochMs` only for records. */
object AndroidTime : TimeSource {
    override fun nowMs(): Long = SystemClock.elapsedRealtime()
    override fun epochMs(): Long = System.currentTimeMillis()
}
