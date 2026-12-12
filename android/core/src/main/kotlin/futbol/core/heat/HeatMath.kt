package futbol.core.heat

import kotlin.math.abs
import kotlin.math.floor

/**
 * Integer helpers of the Heat_Map (design "Heat map" step 3; the same rules in the Apple_Core,
 * design question Q2).
 */
object HeatMath {
    /** Rounds half away from zero (Swift `.rounded()`), never half to even. */
    fun roundHalfAway(x: Double): Long {
        val r = floor(abs(x) + 0.5)
        return (if (x < 0) -r else r).toLong()
    }

    /** ⌊a / b⌋ for b > 0. */
    fun floorDiv(a: Long, b: Long): Long = Math.floorDiv(a, b)

    /** a / b rounded half up, for b > 0: ⌊(a + b/2) / b⌋. */
    fun roundDiv(a: Long, b: Long): Long = Math.floorDiv(a + b / 2, b)
}
