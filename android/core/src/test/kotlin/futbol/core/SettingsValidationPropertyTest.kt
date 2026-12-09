package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// Port of garmin/test/SettingsValidationPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 11: Settings validation
// For any value passed to setHalfLength, setNumPeriods (with any minAllowed) or setPosition,
// the setter accepts it iff it is an Int (Monkey C Number) in range (numPeriods: max(1,
// minAllowed)..4); an accepted value is applied and written (a Half Length below the ET Length
// also lowers and writes etLen); a rejected value changes nothing and writes nothing.
// **Validates: Requirements 8.1, 8.2, 11.1 (futbol-activity-tracker)**
//
// Values: Int, Float, Long, String, Boolean and null, as on Garmin.
class SettingsValidationPropertyTest {
    private companion object {
        const val ITERATIONS = 150
        const val STEPS = 12
        const val SEED_BASE = 1100
    }

    private class Gen(val value: Any?, val isNum: Boolean)

    private fun genInt(rng: Prng, lo: Int, hi: Int): Int =
        when (rng.intIn(0, 5)) {
            0 -> rng.intIn(lo, hi)
            1 -> if (rng.bool()) lo else hi
            2 -> if (rng.bool()) lo - 1 else hi + 1
            3 -> lo - rng.intIn(1, 1000)
            4 -> hi + rng.intIn(1, 1000)
            else -> rng.pick(listOf(0, -1, Int.MAX_VALUE, Int.MIN_VALUE))
        }

    private fun genValue(rng: Prng, lo: Int, hi: Int): Gen {
        val n = genInt(rng, lo, hi)
        return when (rng.intIn(0, 8)) {
            0, 1, 2, 3 -> Gen(n, true)
            4 -> Gen(n.toFloat(), false)
            5 -> Gen(n.toLong(), false)
            6 -> Gen(n.toString(), false)
            7 -> Gen(rng.bool(), false)
            else -> Gen(null, false)
        }
    }

    private fun checkStep(seed: Int, step: Int, rng: Prng, store: FakeStore, model: SettingsModel) {
        val field = rng.intIn(0, 2)
        val lo: Int
        val hi: Int
        val key: String
        var minAllowed = 0
        val before: Int
        when (field) {
            0 -> {
                lo = 1
                hi = 60
                key = "halfLen"
                before = model.halfLength()
            }
            1 -> {
                minAllowed = rng.intIn(-3, 6)
                lo = if (minAllowed > 1) minAllowed else 1
                hi = 4
                key = "numPeriods"
                before = model.numPeriods()
            }
            else -> {
                lo = 0
                hi = 4
                key = "position"
                before = model.position()
            }
        }
        val g = genValue(rng, if (lo <= hi) lo else 1, hi)
        val expectOk = g.isNum && (g.value as Int) >= lo && g.value <= hi
        val writesBefore = store.writeCount
        val etBefore = model.etLength()
        val ok: Boolean
        val after: Int
        val name: String
        when (field) {
            0 -> {
                ok = model.setHalfLength(g.value)
                after = model.halfLength()
                name = "setHalfLength(${describe(g.value)})"
            }
            1 -> {
                ok = model.setNumPeriods(g.value, minAllowed)
                after = model.numPeriods()
                name = "setNumPeriods(${describe(g.value)}, $minAllowed)"
            }
            else -> {
                ok = model.setPosition(g.value)
                after = model.position()
                name = "setPosition(${describe(g.value)})"
            }
        }
        fun bad(msg: String): Nothing = fail("Property 11 failed: seed=$seed step=$step op=$name: $msg")
        if (ok != expectOk) bad("returned $ok, expected $expectOk")
        if (expectOk) {
            val n = g.value as Int
            if (after != n) bad("accepted but getter is $after")
            val clamp = field == 0 && etBefore > n
            if (store.writeCount != writesBefore + (if (clamp) 2 else 1) || store.data[key] != Stored.Int(n)) {
                bad("accepted but store not written")
            }
            val expEt = if (clamp) n else etBefore
            if (model.etLength() != expEt || (clamp && store.data["etLen"] != Stored.Int(n))) {
                bad("etLength ${model.etLength()} expected $expEt")
            }
        } else {
            if (after != before) bad("rejected but value changed $before -> $after")
            if (store.writeCount != writesBefore || model.etLength() != etBefore) bad("rejected but store was written")
        }
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val store = FakeStore()
        val model = SettingsModel(store)
        model.load()
        for (step in 0 until STEPS) checkStep(seed, step, rng, store, model)
    }

    @Test
    fun settingsValidationProperty() {
        var runs = 0
        for (i in 0 until ITERATIONS) {
            runSeed(SEED_BASE + i)
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }
}
