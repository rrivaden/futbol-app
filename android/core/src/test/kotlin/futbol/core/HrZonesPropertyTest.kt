package futbol.core

import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/HrZonesPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 21: HR zone lookup
// For any ascending 6-element zone array and any hr, zoneFor returns z in 1..5 with
// zones[z-1] <= hr <= zones[z] (5 when above the top). It returns null for hr < zones[0], a
// null hr, or invalid zones.
// Validates: Requirements 3.3
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
class HrZonesPropertyTest {
    private companion object {
        const val ITERATIONS = 200
        const val SEED_VALID = 2100
        const val SEED_INVALID = 2150000
    }

    // Non-decreasing 6 values; about 1 in 4 steps is zero, so equal neighbours occur.
    private fun genZones(rng: Prng): MutableList<Int> {
        val zones = MutableList(6) { 0 }
        zones[0] = rng.intIn(40, 120)
        for (i in 1 until 6) {
            val step = if (rng.intIn(0, 3) == 0) 0 else rng.intIn(1, 30)
            zones[i] = zones[i - 1] + step
        }
        return zones
    }

    // hr below, inside, on a boundary, next to a boundary, or above the zones.
    private fun genHr(rng: Prng, zones: List<Int>): Int = when (rng.intIn(0, 4)) {
        0 -> zones[0] - rng.intIn(1, 50)
        1 -> rng.intIn(zones[0], zones[5])
        2 -> zones[rng.intIn(0, 5)]
        3 -> zones[rng.intIn(0, 5)] + (if (rng.bool()) 1 else -1)
        else -> zones[5] + rng.intIn(1, 60)
    }

    // Wrong size (0..5 or 7..9) or a strictly decreasing pair.
    private fun genInvalid(rng: Prng): List<Int> {
        val base = genZones(rng)
        if (rng.bool()) {
            val size = if (rng.bool()) rng.intIn(0, 5) else rng.intIn(7, 9)
            val out = ArrayList<Int>(size)
            for (i in 0 until size) out.add(if (i < 6) base[i] else base[5] + rng.intIn(0, 30) * (i - 5))
            return out
        }
        val k = rng.intIn(0, 4)
        base[k + 1] = base[k] - rng.intIn(1, 30)
        return base
    }

    private fun fail21(seed: Int, step: String, msg: String): Nothing =
        fail("Property 21 failed: seed=$seed step=$step op=zoneFor: $msg")

    private fun runValidSeed(seed: Int) {
        val rng = Prng(seed)
        val zones = genZones(rng)
        val ctx = "zones $zones"
        if (!HrZones.isValid(zones)) fail21(seed, "isValid", "$ctx rejected")
        if (HrZones.zoneFor(null, zones) != null) fail21(seed, "null-hr", "$ctx gave non-null")
        for (j in 0 until 5) {
            val hr = genHr(rng, zones)
            val step = "hr#$j"
            val c = "$ctx hr $hr"
            val z = HrZones.zoneFor(hr, zones)
            if (hr < zones[0]) {
                if (z != null) fail21(seed, step, "$c below zones[0] gave $z")
                continue
            }
            if (z == null || z < 1 || z > 5) fail21(seed, step, "$c gave $z")
            if (hr > zones[5]) {
                if (z != 5) fail21(seed, step, "$c above top gave $z")
                continue
            }
            if (!(zones[z - 1] <= hr && hr <= zones[z])) fail21(seed, step, "$c outside zone $z")
            if (z > 1 && hr <= zones[z - 1]) fail21(seed, step, "$c zone $z not lowest")
        }
    }

    private fun runInvalidSeed(it: Int) {
        val seed = SEED_INVALID + it
        val rng = Prng(seed)
        val zones = if (it % 20 == 0) null else genInvalid(rng)
        val ctx = "zones $zones"
        if (HrZones.isValid(zones)) fail21(seed, "isValid", "$ctx accepted")
        for (j in 0 until 5) {
            val hr = rng.intIn(0, 250)
            val z = HrZones.zoneFor(hr, zones)
            if (z != null) fail21(seed, "hr#$j", "$ctx hr $hr gave $z")
        }
    }

    @Test
    fun hrZonesPropertyValid() {
        for (it in 0 until ITERATIONS) runValidSeed(SEED_VALID + it)
    }

    @Test
    fun hrZonesPropertyInvalid() {
        for (it in 0 until ITERATIONS) runInvalidSeed(it)
    }
}
