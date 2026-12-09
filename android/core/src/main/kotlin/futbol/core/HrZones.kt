package futbol.core

/**
 * HR-zone lookup, ported from garmin/source/core/HrZones.mc. Zone array:
 * [zone1 min, zone1 max, zone2 max, zone3 max, zone4 max, zone5 max].
 * New on Wear OS and watchOS: [fromMaxHr], because there is no profile zone API (design F10).
 */
object HrZones {
    const val ZONE_COUNT = 5
    const val MAX_HR_MIN = 100
    const val MAX_HR_MAX = 230

    /**
     * Zone 1..5 with zones[z-1] <= hr <= zones[z], the lowest such z on a boundary; 5 above
     * zones[5]. Null for null hr, invalid zones, or hr < zones[0].
     */
    fun zoneFor(hr: Int?, zones: List<Int>?): Int? {
        if (hr == null || zones == null || !isValid(zones)) return null
        if (hr < zones[0]) return null
        for (i in 1..ZONE_COUNT) {
            if (hr <= zones[i]) return i
        }
        return ZONE_COUNT
    }

    /** True for exactly ZONE_COUNT + 1 values with zones[i] <= zones[i+1]. */
    fun isValid(zones: List<Int>?): Boolean {
        if (zones == null || zones.size != ZONE_COUNT + 1) return false
        for (i in 0 until ZONE_COUNT) {
            if (zones[i] > zones[i + 1]) return false
        }
        return true
    }

    /**
     * Zones from the Max HR setting (multi-platform-watch-apps Property 5, Requirement 6.3):
     * [(50m+50)/100, (60m+50)/100, (70m+50)/100, (80m+50)/100, (90m+50)/100, m], integer
     * division, so round-half-up of 50 %..90 %. Null outside 100..230 (the setting's range).
     */
    fun fromMaxHr(max: Int): List<Int>? {
        if (max < MAX_HR_MIN || max > MAX_HR_MAX) return null
        return listOf(
            (50 * max + 50) / 100,
            (60 * max + 50) / 100,
            (70 * max + 50) / 100,
            (80 * max + 50) / 100,
            (90 * max + 50) / 100,
            max,
        )
    }
}
