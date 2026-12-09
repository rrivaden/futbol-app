package futbol.core

import futbol.core.testfakes.Prng
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/UnitsPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 19: Unit conversion
// For any m >= 0 and mps >= 0, metric conversion gives m/1000 km and mps*3.6 km/h, statute
// conversion gives m/1609.344 mi and mps*2.2369363 mph, within 1e-4 relative error. A null
// input gives null.
// **Validates: Requirements 3.9**
//
// Expected values use the literal factors of the property, not the constants in Units.kt.
// Generated values are built as Float, as on Garmin, then widened to Double.
class UnitsPropertyTest {
    private companion object {
        const val SEEDS = 100
        const val STEPS = 5
        const val REL_TOL = 1e-4
        const val ABS_TOL = 1e-9
    }

    private fun close(got: Double?, expected: Double): Boolean =
        got != null && abs(got - expected) <= REL_TOL * abs(expected) + ABS_TOL

    // Metres in [0, 200 km] with centimetre resolution; step 0 is 0.
    private fun genMetres(rng: Prng, step: Int): Double =
        if (step == 0) 0.0 else (rng.intIn(0, 20000000).toFloat() / 100.0f).toDouble()

    // m/s in [0, 15] with 1e-5 resolution; step 0 is 0.
    private fun genMps(rng: Prng, step: Int): Double =
        if (step == 0) 0.0 else (rng.intIn(0, 1500000).toFloat() / 100000.0f).toDouble()

    private fun runDistanceSeed(seed: Int) {
        val rng = Prng(seed)
        for (step in 0 until STEPS) {
            val m = genMetres(rng, step)
            val km = Units.distance(m, UnitSystem.METRIC)
            val mi = Units.distance(m, UnitSystem.STATUTE)
            if (!close(km, m / 1000.0) || !close(mi, m / 1609.344)) {
                fail("Property 19 failed: seed=$seed step=$step op=distance m=$m km=$km mi=$mi")
            }
        }
    }

    private fun runSpeedSeed(seed: Int) {
        val rng = Prng(seed)
        for (step in 0 until STEPS) {
            val mps = genMps(rng, step)
            val kmh = Units.speed(mps, UnitSystem.METRIC)
            val mph = Units.speed(mps, UnitSystem.STATUTE)
            if (!close(kmh, mps * 3.6) || !close(mph, mps * 2.2369363)) {
                fail("Property 19 failed: seed=$seed step=$step op=speed mps=$mps kmh=$kmh mph=$mph")
            }
        }
    }

    @Test
    fun unitsPropertyDistance() {
        for (seed in 1..SEEDS) runDistanceSeed(seed)
    }

    @Test
    fun unitsPropertySpeed() {
        for (seed in 1..SEEDS) runSpeedSeed(seed)
    }

    @Test
    fun unitsPropertyNull() {
        for (seed in 1..SEEDS) {
            val units = Prng(seed).pick(UnitSystem.entries)
            if (Units.distance(null, units) != null || Units.speed(null, units) != null) {
                fail("Property 19 failed: seed=$seed step=0 op=null units=$units")
            }
        }
    }
}
