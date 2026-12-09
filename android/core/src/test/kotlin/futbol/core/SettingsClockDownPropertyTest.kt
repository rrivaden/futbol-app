package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/SettingsClockDownPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 2: Count down on by default (C4)
// A missing or non-Boolean stored clockDown loads as true (count down), whatever the other keys.
// Feature: match-clock-and-labels-fix, Property 3: Stored Count down wins
// A stored Boolean clockDown loads as stored and leaves the other keys' load rules unchanged;
// setClockDown(v) then a reload gives v and the same other settings.
// **Validates: Requirements 2.6 (Property 2); 3.5, 3.12 (Property 3) (match-clock-and-labels-fix)**
//
// Differences from Garmin: no remindOff (Garmin-only): its stored value is still drawn and put
// (noise) but not checked, and dismissReminder() is dropped from the round-trip. The Monkey C
// Array and Dictionary values have no `Stored` form; they are replaced by a Long beyond 32 bits.
class SettingsClockDownPropertyTest {
    private companion object {
        const val ITERATIONS = 200
        const val SEED = 21000
        const val PRES_ITERATIONS = 200
        const val PRES_SEED = 31000
    }

    private fun anyValue(rng: Prng, lo: Int, hi: Int, boolKey: Boolean): Any? =
        when (rng.intIn(0, 5)) {
            0 -> null
            1 -> if (boolKey) rng.bool() else rng.intIn(lo, hi)
            2 -> if (boolKey) rng.intIn(0, 1) else hi + rng.intIn(1, 1000)
            3 -> "x" + rng.intIn(0, 99)
            4 -> rng.intIn(lo, hi).toFloat()
            else -> TWO_POW_32 + rng.intIn(lo, hi)
        }

    private fun badClockDown(rng: Prng): Any? =
        when (rng.intIn(0, 6)) {
            0 -> null
            1 -> rng.intIn(0, 1)
            2 -> if (rng.bool()) "true" else "false"
            3 -> rng.intIn(0, 1).toFloat()
            4 -> rng.intIn(0, 1).toLong()
            else -> TWO_POW_32 + 1
        }

    private fun refNum(v: Any?, lo: Int, hi: Int, dflt: Int): Int = if (v is Int && v >= lo && v <= hi) v else dflt

    private fun refBool(v: Any?, dflt: Boolean): Boolean = if (v is Boolean) v else dflt

    private fun dump(s: SettingsModel): String =
        "halfLen ${s.halfLength()}, numPeriods ${s.numPeriods()}, position ${s.position()}, scoreOn ${s.scoreEnabled()}, " +
            "clockDown ${s.clockDown()}, maxHr ${s.maxHr()}"

    @Test
    fun settingsClockDownDefaultEmpty() {
        val s = SettingsModel(FakeStore())
        s.load()
        assertTrue(s.clockDown(), "Property 2 failed: empty storage loaded clockDown() == false")
    }

    @Test
    fun settingsClockDownDefaultProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED + it
            val rng = Prng(seed)
            val store = FakeStore()
            store.put("halfLen", anyValue(rng, 1, 60, false))
            store.put("numPeriods", anyValue(rng, 1, 4, false))
            store.put("position", anyValue(rng, 0, 4, false))
            store.put("scoreOn", anyValue(rng, 0, 1, true))
            store.put("remindOff", anyValue(rng, 0, 1, true))
            val cd = badClockDown(rng)
            store.put("clockDown", cd)
            val s = SettingsModel(store)
            s.load()
            if (!s.clockDown()) {
                fail("Property 2 failed: seed=$seed step=0: stored clockDown ${describe(cd)} loaded false, expected true")
            }
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    @Test
    fun settingsClockDownStoredWinsProperty() {
        var runs = 0
        for (it in 0 until PRES_ITERATIONS) {
            val seed = PRES_SEED + it
            val rng = Prng(seed)
            val store = FakeStore()
            val hl = anyValue(rng, 1, 60, false)
            val np = anyValue(rng, 1, 4, false)
            val pos = anyValue(rng, 0, 4, false)
            val so = anyValue(rng, 0, 1, true)
            val ro = anyValue(rng, 0, 1, true)
            val b = rng.bool()
            store.put("halfLen", hl)
            store.put("numPeriods", np)
            store.put("position", pos)
            store.put("scoreOn", so)
            store.put("remindOff", ro)
            store.data["clockDown"] = Stored.Bool(b)
            val s = SettingsModel(store)
            s.load()
            val ok =
                s.clockDown() == b &&
                    s.halfLength() == refNum(hl, 1, 60, 45) &&
                    s.numPeriods() == refNum(np, 1, 4, 2) &&
                    s.position() == refNum(pos, 0, 4, 0) &&
                    s.scoreEnabled() == refBool(so, true)
            if (!ok) {
                fail(
                    "Property 3 failed: seed=$seed step=0: stored clockDown $b, halfLen ${describe(hl)}, numPeriods ${describe(np)}, " +
                        "position ${describe(pos)}, scoreOn ${describe(so)} loaded ${dump(s)}",
                )
            }
            runs++
        }
        assertEquals(PRES_ITERATIONS, runs)
    }

    @Test
    fun settingsClockDownRoundTripProperty() {
        var runs = 0
        for (it in 0 until PRES_ITERATIONS) {
            val seed = PRES_SEED + 500 + it
            val rng = Prng(seed)
            val store = FakeStore()
            store.data["clockDown"] = Stored.Bool(rng.bool())
            if (rng.bool()) store.data["remindOff"] = Stored.Bool(rng.bool())
            val s = SettingsModel(store)
            s.load()
            val v = rng.bool()
            s.setClockDown(v)
            if (rng.bool()) s.setHalfLength(rng.intIn(1, 60))
            if (rng.bool()) s.setNumPeriods(rng.intIn(1, 4), 1)
            if (rng.bool()) s.setPosition(rng.intIn(0, 4))
            if (rng.bool()) s.setScoreEnabled(rng.bool())
            val before = dump(s)
            val r = SettingsModel(store)
            r.load()
            val after = dump(r)
            if (r.clockDown() != v || before != after) {
                fail("Property 3 failed: seed=$seed step=reload: setClockDown($v); before reload $before; after reload $after")
            }
            runs++
        }
        assertEquals(PRES_ITERATIONS, runs)
    }
}
