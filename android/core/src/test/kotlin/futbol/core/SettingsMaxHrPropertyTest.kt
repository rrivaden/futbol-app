package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// New on Wear OS and watchOS (no Garmin counterpart).
//
// Feature: multi-platform-watch-apps, Property 4: Settings round-trip with Max HR
// All keys including maxHr round-trip; invalid stored values load defaults.
// **Validates: Requirements 6.3, 6.6**
//
// Part 1 sets random valid values for every key (maxHr a value in 100..230 or Off) and reloads
// from the same store. Part 2 stores, per key, a valid value or an invalid one (missing, out of
// range, Long beyond 32 bits, Double, Text, wrong Bool/Int) and checks load() against a reference.
class SettingsMaxHrPropertyTest {
    private companion object {
        const val ITERATIONS = 200
        const val SEED_ROUND_TRIP = 4000
        const val SEED_LOAD = 4500
    }

    private fun snapshot(m: SettingsModel): List<Any?> =
        listOf(m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.clockDown(), m.etLength(), m.knockout(), m.maxHr())

    @Test
    fun roundTripProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_ROUND_TRIP + it
            val rng = Prng(seed)
            val store = FakeStore()
            val m = SettingsModel(store)
            m.load()
            val half = rng.intIn(1, 60)
            val maxHr: Int? = if (rng.intIn(0, 3) == 0) null else rng.intIn(100, 230)
            val exp = listOf(half, rng.intIn(1, 4), rng.intIn(0, 4), rng.bool(), rng.bool(), rng.intIn(1, half), rng.bool(), maxHr)
            if (rng.bool()) m.setMaxHr(rng.intIn(100, 230)) // an earlier value that the later set replaces
            val ok =
                m.setHalfLength(exp[0]) && m.setNumPeriods(exp[1], 1) && m.setPosition(exp[2]) && m.setScoreEnabled(exp[3]) &&
                    m.setClockDown(exp[4]) && m.setEtLength(exp[5]) && m.setKnockout(exp[6]) && m.setMaxHr(exp[7])
            if (!ok || m.lastWriteFailed()) fail("Property 4 failed: seed=$seed step=set: a valid setter was rejected or failed for $exp")
            val r = SettingsModel(store)
            r.load()
            if (snapshot(r) != exp) fail("Property 4 failed: seed=$seed step=reload: loaded ${snapshot(r)} expected $exp")
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    // A stored value for an Int key in lo..hi: (value or null for absent, valid).
    private fun genInt(rng: Prng, lo: Int, hi: Int): Pair<Any?, Boolean> {
        val n = rng.intIn(lo, hi)
        return when (rng.intIn(0, 7)) {
            0, 1, 2 -> n to true
            3 -> null to false
            4 -> (if (rng.bool()) lo - rng.intIn(1, 1000) else hi + rng.intIn(1, 1000)) to false
            5 -> (if (rng.bool()) TWO_POW_32 + n else n.toLong()) to false
            6 -> n.toDouble() to false
            else -> (if (rng.bool()) n.toString() else rng.bool()) to false
        }
    }

    private fun genBool(rng: Prng): Pair<Any?, Boolean> =
        when (rng.intIn(0, 4)) {
            0, 1 -> rng.bool() to true
            2 -> null to false
            3 -> rng.intIn(0, 1) to false
            else -> (if (rng.bool()) "true" else 1.0) to false
        }

    @Test
    fun invalidStoredValuesLoadDefaultsProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_LOAD + it
            val rng = Prng(seed)
            val half = genInt(rng, 1, 60)
            val periods = genInt(rng, 1, 4)
            val pos = genInt(rng, 0, 4)
            val score = genBool(rng)
            val down = genBool(rng)
            val et = genInt(rng, 1, 60)
            val ko = genBool(rng)
            val hr = genInt(rng, 100, 230)
            val store = FakeStore()
            store.put("halfLen", half.first)
            store.put("numPeriods", periods.first)
            store.put("position", pos.first)
            store.put("scoreOn", score.first)
            store.put("clockDown", down.first)
            store.put("etLen", et.first)
            store.put("knockout", ko.first)
            store.put("maxHr", hr.first)
            fun <T> pick(g: Pair<Any?, Boolean>, d: T): Any? = if (g.second) g.first else d
            val expHalf = pick(half, 45) as Int
            val expEt = minOf(pick(et, 15) as Int, expHalf)
            val exp = listOf(expHalf, pick(periods, 2), pick(pos, 0), pick(score, true), pick(down, true), expEt, pick(ko, false), pick(hr, null))
            val s = SettingsModel(store)
            s.load()
            if (snapshot(s) != exp) {
                fail(
                    "Property 4 failed: seed=$seed step=load: stored halfLen ${describe(half.first)} numPeriods ${describe(periods.first)} " +
                        "position ${describe(pos.first)} scoreOn ${describe(score.first)} clockDown ${describe(down.first)} " +
                        "etLen ${describe(et.first)} knockout ${describe(ko.first)} maxHr ${describe(hr.first)}: loaded ${snapshot(s)} expected $exp",
                )
            }
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }
}
