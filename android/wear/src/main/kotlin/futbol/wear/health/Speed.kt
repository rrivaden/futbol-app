package futbol.wear.health

import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** Shared validation rules of [HsMetrics] and [RouteGate] (phase 5 plan §3). */
object Valid {
    const val MAX_ACCURACY_M = 50.0
    const val MAX_FIX_GAP_MS = 5_000L
    const val MAX_SPEED_MPS = 15.0

    fun hr(v: Double?): Int? = v?.takeIf { it.isFinite() && it in 20.0..250.0 }?.let { Math.round(it).toInt() }
    fun speed(v: Double?): Double? = v?.takeIf { it.isFinite() && it in 0.0..MAX_SPEED_MPS }
    fun fix(f: LocationFix): Boolean =
        f.lat.isFinite() && f.lon.isFinite() && f.lat in -90.0..90.0 && f.lon in -180.0..180.0 &&
            f.accuracyM != null && f.accuracyM.isFinite() && f.accuracyM >= 0 && f.accuracyM <= MAX_ACCURACY_M

    /** Great-circle distance in metres. */
    fun distanceM(a: LocationFix, b: LocationFix): Double {
        val r = 6_371_008.8
        val p1 = Math.toRadians(a.lat); val p2 = Math.toRadians(b.lat)
        val dp = p2 - p1; val dl = Math.toRadians(b.lon - a.lon)
        val h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(sqrt(h.coerceIn(0.0, 1.0)))
    }
}

/**
 * Computed speed (S4: `SOCCER` offers no `SPEED` on API 37): from two consecutive LOCATION
 * fixes, both valid (≤ 50 m accuracy) and at most 5 s apart, distance / Δt; anything else, or a
 * result outside 0–15 m/s, gives null. "Consecutive" counts every fix, so an invalid fix also
 * breaks the next pair.
 */
class SpeedFallback {
    private var prev: LocationFix? = null

    fun offer(fix: LocationFix): Double? {
        val p = prev
        prev = fix
        if (p == null || !Valid.fix(p) || !Valid.fix(fix)) return null
        val dt = fix.bootMs - p.bootMs
        if (dt <= 0 || dt > Valid.MAX_FIX_GAP_MS) return null
        return Valid.speed(Valid.distanceM(p, fix) * 1000.0 / dt)
    }

    fun reset() { prev = null }
}
