package futbol.core

import java.math.BigDecimal
import java.math.RoundingMode

/**
 * Core text formatting, ported from garmin/source/core/Format.mc (design "Core modules").
 * Pure functions. Times are `Long` ms (the Garmin `Number` is 32-bit).
 */
object Format {
    const val NO_VALUE = "--"
    private const val TAG = "Format"

    /**
     * "--" for null; otherwise floor(ms / 1000) seconds as "mm:ss" with at least two minute
     * digits (6303000 -> "105:03"). Negative input clamps to "00:00" before dividing.
     */
    fun mmss(ms: Long?): String {
        if (ms == null) return NO_VALUE
        val totalS = if (ms < 0) 0L else ms / 1000
        val minutes = totalS / 60
        val seconds = totalS % 60
        return pad2(minutes) + ":" + pad2(seconds)
    }

    /**
     * Match Clock value to display (Req 3.11), in ms for [mmss]. Count up (or countDown with
     * halfMs <= 0): clockMs. Count down while clockMs < halfMs: the remaining time rounded up
     * to the whole second. From Half Length on, the count-up value. Display only.
     */
    fun displayClockMs(clockMs: Long, halfMs: Long, countDown: Boolean): Long {
        if (!countDown || halfMs <= 0 || clockMs >= halfMs) return clockMs
        val left = halfMs - (if (clockMs > 0) clockMs else 0L)
        return ((left + 999) / 1000) * 1000
    }

    /** True when [displayClockMs] shows the remaining time (the "left" hint). */
    fun isCountingDown(clockMs: Long, halfMs: Long, countDown: Boolean): Boolean =
        countDown && halfMs > 0 && clockMs < halfMs

    /** "+" + mmss(ms), used for the Stoppage display. */
    fun plusMmss(ms: Long): String = "+" + mmss(ms)

    /**
     * "--" for null; otherwise the value with [decimals] digits after the point, rounded as
     * printf does (exact binary value, ties half to even). Integer types (Int, Long) with
     * decimals <= 0 print exactly; a non-integer with decimals < 0 uses scale 0 (Garmin
     * "%.0f"). NaN and infinity give "--" (logged at debug). A negative input that rounds to
     * zero keeps its sign ("-0", "-0.0"), as printf on Garmin.
     */
    fun metric(v: Number?, decimals: Int, log: Logger? = null): String {
        if (v == null) return NO_VALUE
        if (decimals <= 0 && (v is Int || v is Long)) return v.toString()
        val d = v.toDouble()
        if (d.isNaN() || d.isInfinite()) {
            log?.d(TAG, "metric: non-finite value $d")
            return NO_VALUE
        }
        val scale = if (decimals < 0) 0 else decimals
        val rounded = BigDecimal(d).setScale(scale, RoundingMode.HALF_EVEN)
        val text = rounded.toPlainString()
        // printf keeps the sign of a negative value (or -0.0) that rounds to zero.
        return if (rounded.signum() == 0 && Math.copySign(1.0, d) < 0) "-$text" else text
    }

    /**
     * Summary score line (Req 7.3, 7.4; extra-time-and-penalties Property 15). home/away null
     * means score tracking off; penHome/penAway null means no Shootout. A side counts only
     * when both of its values are non-null. ASCII "-" only.
     */
    fun scoreLine(home: Int?, away: Int?, penHome: Int?, penAway: Int?): String? {
        val pens = if (penHome != null && penAway != null) "$penHome-$penAway" else null
        if (home != null && away != null) {
            val score = "$home-$away"
            return if (pens == null) score else "$score ($pens pen)"
        }
        return if (pens == null) null else "Pens $pens"
    }

    private fun pad2(n: Long): String = if (n < 10) "0$n" else n.toString()
}
