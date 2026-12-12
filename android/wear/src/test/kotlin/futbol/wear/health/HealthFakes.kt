package futbol.wear.health

import futbol.core.Logger
import futbol.core.TimeSource

internal class ListLog : Logger {
    val lines = mutableListOf<String>()
    override fun e(tag: String, msg: String) { lines += "E $tag: $msg" }
    override fun w(tag: String, msg: String) { lines += "W $tag: $msg" }
    override fun i(tag: String, msg: String) { lines += "I $tag: $msg" }
    override fun d(tag: String, msg: String) { lines += "D $tag: $msg" }
}

internal class FakeTime(var now: Long = 1_000_000L, var epoch: Long = 1_700_000_000_000L) : TimeSource {
    override fun nowMs() = now
    override fun epochMs() = epoch
    fun advance(ms: Long) { now += ms; epoch += ms }
}

/** 1° of latitude in metres for the haversine radius in [Valid.distanceM]. */
internal const val M_PER_DEG = 6_371_008.8 * Math.PI / 180.0

/** A fix [northM] metres north of (40, -3) at boot time [t] ms. */
internal fun fix(t: Long, northM: Double, acc: Double? = 5.0) =
    LocationFix(bootMs = t, epochMs = 1_700_000_000_000L + t, lat = 40.0 + northM / M_PER_DEG, lon = -3.0, accuracyM = acc)
