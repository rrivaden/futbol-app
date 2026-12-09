package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// Port of garmin/test/SettingsDefaultsPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 13: Settings defaults on invalid storage
// For any store where each key is valid, missing, out of range or of the wrong type, load()
// gives the stored value when valid and the key's default otherwise; it writes only the capped
// etLen (extra-time-and-penalties Req 3.4).
// **Validates: Requirements 4.1, 8.4, 11.2 (futbol-activity-tracker)**
//
// Differences from Garmin: no remindOff key (Garmin-only). The Monkey C Array and Dictionary
// wrong types have no `Stored` form; they are replaced by a Long beyond 32 bits whose toInt()
// is the valid value (the truncation trap). maxHr is drawn last (after knockout), so the
// earlier draws match the Garmin sequence per seed.
class SettingsDefaultsPropertyTest {
    private companion object {
        const val ITERATIONS = 300
        const val SEED = 1300
        const val K_VALID = 0
        const val K_MISSING = 1
        const val K_RANGE = 2 // Int, out of range (numeric keys only)
    }

    private class Gen(val present: Boolean = true, val valid: Boolean = false, val value: Any? = null, val desc: String = "")

    private fun wrongType(rng: Prng, n: Int, boolKey: Boolean): Gen {
        val kind = rng.intIn(0, if (boolKey) 7 else 6)
        return when (kind) {
            0 -> Gen(value = n.toFloat(), desc = "Float $n")
            1 -> Gen(value = n.toLong(), desc = "Long $n")
            2 -> Gen(value = n.toDouble(), desc = "Double $n")
            3 -> Gen(value = n.toString(), desc = "String \"$n\"")
            4 -> {
                val b = rng.bool()
                if (boolKey) Gen(value = if (b) "true" else "false", desc = "String \"$b\"") else Gen(value = b, desc = "Boolean $b")
            }
            5, 6 -> Gen(value = TWO_POW_32 + n, desc = "Long ${TWO_POW_32 + n}")
            else -> {
                val v = rng.intIn(0, 1)
                Gen(value = v, desc = "Int $v")
            }
        }
    }

    private fun genNumber(rng: Prng, lo: Int, hi: Int): Gen =
        when (rng.intIn(0, 3)) {
            K_VALID -> {
                val r = rng.intIn(0, 3)
                val n = if (r == 0) lo else if (r == 1) hi else rng.intIn(lo, hi)
                Gen(valid = true, value = n, desc = "Int $n")
            }
            K_MISSING -> Gen(present = false, desc = "missing")
            K_RANGE -> {
                val n =
                    when (rng.intIn(0, 3)) {
                        0 -> lo - 1
                        1 -> hi + 1
                        2 -> lo - rng.intIn(1, 100000)
                        else -> hi + rng.intIn(1, 100000)
                    }
                Gen(value = n, desc = "Int $n")
            }
            else -> wrongType(rng, rng.intIn(lo, hi), false)
        }

    private fun genBool(rng: Prng): Gen =
        when (rng.intIn(0, 2)) {
            0 -> {
                val b = rng.bool()
                Gen(valid = true, value = b, desc = "Boolean $b")
            }
            1 -> Gen(present = false, desc = "missing")
            else -> wrongType(rng, rng.intIn(0, 60), true)
        }

    private fun FakeStore.put(key: String, g: Gen) {
        if (g.present) data[key] = storedOf(g.value) ?: error("present value is null")
    }

    private fun check(seed: Int, step: String, cond: Boolean, msg: () -> String) {
        if (!cond) fail("Property 13 failed: seed=$seed step=$step: ${msg()}")
    }

    @Test
    fun settingsDefaultsProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            runSeed(SEED + it)
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val half = genNumber(rng, 1, 60)
        val periods = genNumber(rng, 1, 4)
        val pos = genNumber(rng, 0, 4)
        val score = genBool(rng)
        val remind = genBool(rng) // drawn to keep the Garmin sequence; stored as noise
        val down = genBool(rng)
        val et = genNumber(rng, 1, 60)
        val ko = genBool(rng)
        val maxHr = genNumber(rng, 100, 230)
        val store = FakeStore()
        store.put("halfLen", half)
        store.put("numPeriods", periods)
        store.put("position", pos)
        store.put("scoreOn", score)
        store.put("remindOff", remind)
        store.put("clockDown", down)
        store.put("etLen", et)
        store.put("knockout", ko)
        store.put("maxHr", maxHr)
        val s = SettingsModel(store)
        s.load()
        var exp = if (half.valid) half.value as Int else 45
        check(seed, "halfLen", s.halfLength() == exp) { "stored ${half.desc} loaded ${s.halfLength()} expected $exp" }
        exp = if (periods.valid) periods.value as Int else 2
        check(seed, "numPeriods", s.numPeriods() == exp) { "stored ${periods.desc} loaded ${s.numPeriods()} expected $exp" }
        exp = if (pos.valid) pos.value as Int else 0
        check(seed, "position", s.position() == exp) { "stored ${pos.desc} loaded ${s.position()} expected $exp" }
        var expB = if (score.valid) score.value as Boolean else true
        check(seed, "scoreOn", s.scoreEnabled() == expB) { "stored ${score.desc} loaded ${s.scoreEnabled()} expected $expB" }
        expB = if (down.valid) down.value as Boolean else true
        check(seed, "clockDown", s.clockDown() == expB) { "stored ${down.desc} loaded ${s.clockDown()} expected $expB" }
        exp = if (et.valid) et.value as Int else 15
        val capped = exp > s.halfLength()
        if (capped) exp = s.halfLength()
        check(seed, "etLen", s.etLength() == exp) { "stored ${et.desc} loaded ${s.etLength()} expected $exp" }
        expB = if (ko.valid) ko.value as Boolean else false
        check(seed, "knockout", s.knockout() == expB) { "stored ${ko.desc} loaded ${s.knockout()} expected $expB" }
        val expHr = if (maxHr.valid) maxHr.value as Int else null
        check(seed, "maxHr", s.maxHr() == expHr) { "stored ${maxHr.desc} loaded ${s.maxHr()} expected $expHr" }
        check(seed, "writes", store.writeCount == (if (capped) 1 else 0) && !s.lastWriteFailed()) {
            "load() wrote ${store.writeCount} values, expected ${if (capped) 1 else 0}"
        }
        if (capped) {
            check(seed, "etLen-stored", store.data["etLen"] == Stored.Int(exp)) { "stored etLen ${store.data["etLen"]} expected the cap $exp" }
        }
    }
}
