package futbol.core

import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// New on Wear OS and watchOS (no Garmin counterpart).
//
// Feature: multi-platform-watch-apps, Property 5: Zones from Max HR
// For every m in 100..230, fromMaxHr(m) equals [(50m+50)/100, (60m+50)/100, (70m+50)/100,
// (80m+50)/100, (90m+50)/100, m] (integer division, so round-half-up), the bounds are strictly
// ascending, and zoneFor(hr) on them is non-decreasing in hr, gives no zone below the first
// bound and zone 5 above m.
// **Validates: Requirements 6.3**
//
// Every m is checked exhaustively (131 values); hr is swept from 0 to m + 60 for each m. The
// seeded part draws extra random hr values per m so a failure logs a replayable seed.
class HrZonesMaxHrPropertyTest {
    private companion object {
        const val SEED = 5000
        const val RANDOM_HR_PER_M = 5
    }

    private fun expected(m: Int): List<Int> =
        listOf((50 * m + 50) / 100, (60 * m + 50) / 100, (70 * m + 50) / 100, (80 * m + 50) / 100, (90 * m + 50) / 100, m)

    private fun runM(m: Int) {
        val seed = SEED + m
        val zones = HrZones.fromMaxHr(m) ?: fail("Property 5 failed: seed=$seed step=0 op=fromMaxHr m=$m gave null")
        if (zones != expected(m)) fail("Property 5 failed: seed=$seed step=0 op=fromMaxHr m=$m gave $zones")
        for (i in 0 until 5) {
            if (zones[i] >= zones[i + 1]) fail("Property 5 failed: seed=$seed step=0 op=ascending m=$m zones=$zones")
        }
        var prev = 0
        for (hr in 0..m + 60) {
            val z = HrZones.zoneFor(hr, zones)
            val ctx = "seed=$seed step=$hr op=zoneFor m=$m hr=$hr z=$z"
            if (hr < zones[0]) {
                if (z != null) fail("Property 5 failed: $ctx below first bound")
                continue
            }
            if (z == null || z < prev) fail("Property 5 failed: $ctx not non-decreasing (prev $prev)")
            if (hr > m && z != 5) fail("Property 5 failed: $ctx above m")
            prev = z
        }
        val rng = Prng(seed)
        for (step in 1..RANDOM_HR_PER_M) {
            val hr = rng.intIn(0, 300)
            val z = HrZones.zoneFor(hr, zones)
            val want = if (hr < zones[0]) null else (1..5).firstOrNull { hr <= zones[it] } ?: 5
            if (z != want) fail("Property 5 failed: seed=$seed step=$step op=zoneFor m=$m hr=$hr z=$z want=$want")
        }
    }

    @Test
    fun zonesFromMaxHr() {
        // The range of the property is 100..230 itself, not whatever the constants say.
        if (HrZones.MAX_HR_MIN != 100 || HrZones.MAX_HR_MAX != 230) {
            fail("Property 5 failed: Max HR range ${HrZones.MAX_HR_MIN}..${HrZones.MAX_HR_MAX}, expected 100..230")
        }
        // The pins of the hrZones table vector.
        val pins = mapOf(
            100 to listOf(50, 60, 70, 80, 90, 100),
            185 to listOf(93, 111, 130, 148, 167, 185),
            230 to listOf(115, 138, 161, 184, 207, 230),
        )
        for ((m, z) in pins) if (HrZones.fromMaxHr(m) != z) fail("Property 5 failed: pin m=$m gave ${HrZones.fromMaxHr(m)}")
        for (m in 100..230) runM(m)
    }
}
