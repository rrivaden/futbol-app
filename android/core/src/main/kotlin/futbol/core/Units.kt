package futbol.core

/** Device unit system (Garmin System.UNIT_METRIC / UNIT_STATUTE). */
enum class UnitSystem { METRIC, STATUTE }

/**
 * Unit conversion for distance and speed, ported from garmin/source/core/Units.mc.
 * shortcut: Double instead of Float, vectors compare within 0.001.
 */
object Units {
    const val METRES_PER_KM = 1000.0
    const val METRES_PER_MILE = 1609.344
    const val KMH_PER_MPS = 3.6
    const val MPH_PER_MPS = 2.2369363

    /** Metres -> km (METRIC) or mi (STATUTE). Null in, null out. */
    fun distance(m: Double?, units: UnitSystem): Double? {
        if (m == null) return null
        return if (units == UnitSystem.STATUTE) m / METRES_PER_MILE else m / METRES_PER_KM
    }

    /** m/s -> km/h (METRIC) or mph (STATUTE). Null in, null out. */
    fun speed(mps: Double?, units: UnitSystem): Double? {
        if (mps == null) return null
        return if (units == UnitSystem.STATUTE) mps * MPH_PER_MPS else mps * KMH_PER_MPS
    }
}
