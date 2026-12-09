package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// Port of garmin/test/SettingsRoundTripPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 12: Settings round-trip
// For any sequence of valid and invalid setter calls on a working store, the model equals the
// expected settings after every step (invalid calls change nothing, a Half Length below the ET
// Length lowers it), and a fresh model loaded from the same store gives the same settings.
// **Validates: Requirements 8.3, 9.6, 11.2 (futbol-activity-tracker); 6.6 (multi-platform-watch-apps)**
//
// Differences from Garmin: no remindOff (Garmin-only); its op (8, dismissReminder) is replaced
// by a maxHr op (a valid value, Off, or a rejected value), so the snapshot carries maxHr in
// place of remindOff. The two Garmin functions (fresh store, reload rounds) stay two tests.
class SettingsRoundTripPropertyTest {
    private companion object {
        const val ITERATIONS = 150
        const val SEED_FRESH = 1200
        const val SEED_RELOAD = 1200000
        const val MAX_STEPS = 20
    }

    // halfLen, numPeriods, position, scoreOn, maxHr, clockDown, etLen, knockout
    private fun defaults(): MutableList<Any?> = mutableListOf(45, 2, 0, true, null, true, 15, false)

    private fun snapshot(m: SettingsModel): List<Any?> =
        listOf(m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.maxHr(), m.clockDown(), m.etLength(), m.knockout())

    private fun describeSnap(a: List<Any?>): String =
        "halfLen=${a[0]} numPeriods=${a[1]} position=${a[2]} scoreOn=${a[3]} maxHr=${a[4]} clockDown=${a[5]} etLen=${a[6]} knockout=${a[7]}"

    private fun badNumber(rng: Prng, lo: Int, hi: Int): Any? =
        when (rng.intIn(0, 5)) {
            0 -> lo - rng.intIn(1, 100)
            1 -> hi + rng.intIn(1, 100)
            2 -> rng.intIn(lo, hi).toFloat()
            3 -> rng.intIn(lo, hi).toString()
            4 -> rng.intIn(lo, hi).toLong()
            else -> null
        }

    // Returns an error text, or null.
    private fun step(rng: Prng, m: SettingsModel, exp: MutableList<Any?>): String? {
        when (rng.intIn(0, 11)) {
            0 -> {
                val v = rng.intIn(1, 60)
                if (!m.setHalfLength(v)) return "setHalfLength($v) rejected"
                exp[0] = v
                if ((exp[6] as Int) > v) exp[6] = v
            }
            1 -> {
                val bad = badNumber(rng, 1, 60)
                if (m.setHalfLength(bad)) return "setHalfLength(${describe(bad)}) accepted"
            }
            2 -> {
                val min = rng.intIn(0, 4)
                val lo = if (min > 1) min else 1
                val v = rng.intIn(lo, 4)
                if (!m.setNumPeriods(v, min)) return "setNumPeriods($v, $min) rejected"
                exp[1] = v
            }
            3 -> {
                val min = rng.intIn(2, 4)
                val bad = if (rng.bool()) rng.intIn(1, min - 1) else badNumber(rng, 1, 4)
                if (m.setNumPeriods(bad, min)) return "setNumPeriods(${describe(bad)}, $min) accepted"
            }
            4 -> {
                val v = rng.intIn(0, 4)
                if (!m.setPosition(v)) return "setPosition($v) rejected"
                exp[2] = v
            }
            5 -> {
                val bad = badNumber(rng, 0, 4)
                if (m.setPosition(bad)) return "setPosition(${describe(bad)}) accepted"
            }
            6 -> {
                val b = rng.bool()
                if (!m.setScoreEnabled(b)) return "setScoreEnabled($b) rejected"
                exp[3] = b
            }
            7 -> {
                val b = rng.bool()
                if (!m.setClockDown(b)) return "setClockDown($b) rejected"
                exp[5] = b
            }
            9 -> {
                val v = rng.intIn(1, exp[0] as Int)
                if (!m.setEtLength(v)) return "setEtLength($v) rejected"
                exp[6] = v
            }
            10 -> {
                val bad = badNumber(rng, 1, exp[0] as Int)
                if (m.setEtLength(bad)) return "setEtLength(${describe(bad)}) accepted"
            }
            11 -> {
                val b = rng.bool()
                if (!m.setKnockout(b)) return "setKnockout($b) rejected"
                exp[7] = b
            }
            else -> {
                // op 8: maxHr (replaces Garmin dismissReminder)
                when (rng.intIn(0, 2)) {
                    0 -> {
                        val v = rng.intIn(100, 230)
                        if (!m.setMaxHr(v)) return "setMaxHr($v) rejected"
                        exp[4] = v
                    }
                    1 -> {
                        if (!m.setMaxHr(null)) return "setMaxHr(null) rejected"
                        exp[4] = null
                    }
                    else -> {
                        val bad = badNumber(rng, 100, 230) ?: (TWO_POW_32 + 185)
                        if (m.setMaxHr(bad)) return "setMaxHr(${describe(bad)}) accepted"
                    }
                }
            }
        }
        if (m.lastWriteFailed()) return "write failed on FakeStore"
        return null
    }

    private fun runSequence(seed: Int, rng: Prng, store: FakeStore, m: SettingsModel, exp: MutableList<Any?>) {
        val n = rng.intIn(1, MAX_STEPS)
        for (s in 0 until n) {
            val err = step(rng, m, exp)
            if (err != null) fail("Property 12 failed: seed=$seed step=$s: $err")
            if (snapshot(m) != exp) {
                fail("Property 12 failed: seed=$seed step=$s: model ${describeSnap(snapshot(m))} expected ${describeSnap(exp)}")
            }
        }
        val r = SettingsModel(store)
        r.load()
        val got = snapshot(r)
        if (got != exp) {
            fail("Property 12 failed: seed=$seed step=reload after $n steps: loaded ${describeSnap(got)} expected ${describeSnap(exp)}")
        }
    }

    @Test
    fun settingsRoundTripPropertyFresh() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_FRESH + it
            val rng = Prng(seed)
            val store = FakeStore()
            val m = SettingsModel(store)
            m.load()
            runSequence(seed, rng, store, m, defaults())
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    @Test
    fun settingsRoundTripPropertyReload() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_RELOAD + it
            val rng = Prng(seed)
            val store = FakeStore()
            val exp = defaults()
            val rounds = rng.intIn(2, 3)
            for (round in 0 until rounds) {
                val m = SettingsModel(store)
                m.load()
                if (snapshot(m) != exp) {
                    fail("Property 12 failed: seed=$seed step=load round $round: loaded ${describeSnap(snapshot(m))} expected ${describeSnap(exp)}")
                }
                runSequence(seed, rng, store, m, exp)
            }
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }
}
