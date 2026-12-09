package futbol.core

import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/SettingsEtKnockoutPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 1: Settings round-trip with ET Length and Knockout
// Valid settings round-trip through the store; invalid ET Length / Knockout values are rejected
// (setters) or load as the default (store); a failed write keeps the value for this run and sets
// lastWriteFailed; ET Length is capped to the Half Length on set and on load (the load cap is the
// only write load makes).
// Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7, 3.8, 3.9, 3.10, 3.12 (extra-time-and-penalties)
//
// Differences from Garmin: no remindOff (Garmin-only); the round-trip draws its flag to keep the
// sequence but does not set it. The Monkey C Array knockout value has no `Stored` form; it is
// replaced by a Long beyond 32 bits.
class SettingsEtKnockoutPropertyTest {
    private companion object {
        const val ITERATIONS = 150
        const val SEED_ROUND_TRIP = 2100
        const val SEED_LOAD = 2200
        const val SEED_REJECT = 2300
        const val SEED_FAIL_WRITE = 2400
        const val SEED_CLAMP = 2500
        const val SEED_LOAD_CAP = 2600
    }

    private fun badEtLength(rng: Prng, max: Int): Any? {
        val n = rng.intIn(1, max)
        return when (rng.intIn(0, 8)) {
            0 -> 0
            1 -> max + 1
            2 -> 1 - rng.intIn(1, 100000)
            3 -> max + rng.intIn(1, 100000)
            4 -> n.toFloat()
            5 -> n.toDouble()
            6 -> n.toLong()
            7 -> n.toString()
            else -> if (rng.bool()) rng.bool() else null
        }
    }

    private fun badKnockout(rng: Prng): Any =
        when (rng.intIn(0, 3)) {
            0 -> rng.intIn(0, 1)
            1 -> if (rng.bool()) "true" else "false"
            2 -> rng.intIn(0, 1).toFloat()
            else -> TWO_POW_32 + 1
        }

    // halfLen, numPeriods, position, scoreOn, clockDown, etLen, knockout
    private fun snapshot(m: SettingsModel): List<Any> =
        listOf(m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.clockDown(), m.etLength(), m.knockout())

    private fun bad(seed: Int, step: String, msg: String): Nothing = fail("Property 1 failed: seed=$seed step=$step: $msg")

    private fun loop(base: Int, body: (Int) -> Unit) {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            body(base + it)
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    @Test
    fun roundTripProperty() =
        loop(SEED_ROUND_TRIP) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            val m = SettingsModel(store)
            m.load()
            val half = rng.intIn(1, 60)
            val r = rng.intIn(0, 3)
            val et = if (r == 0) 1 else if (r == 1) half else rng.intIn(1, half)
            val numPeriods = rng.intIn(1, 4)
            val position = rng.intIn(0, 4)
            val scoreOn = rng.bool()
            rng.bool() // Garmin remindOff draw
            val clockDown = rng.bool()
            val knockout = rng.bool()
            val exp = listOf(half, numPeriods, position, scoreOn, clockDown, et, knockout)
            val ok =
                m.setHalfLength(half) && m.setNumPeriods(numPeriods, 1) && m.setPosition(position) &&
                    m.setScoreEnabled(scoreOn) && m.setClockDown(clockDown) && m.setEtLength(et) && m.setKnockout(knockout)
            if (!ok || m.lastWriteFailed()) bad(seed, "set", "a valid setter was rejected or failed for $exp")
            val rejects = rng.intIn(0, 3)
            for (k in 0 until rejects) {
                val b = badEtLength(rng, half)
                if (m.setEtLength(b)) bad(seed, "reject $k", "setEtLength(${describe(b)}) accepted")
            }
            if (snapshot(m) != exp) bad(seed, "model", "${snapshot(m)} expected $exp")
            val l = SettingsModel(store)
            l.load()
            if (snapshot(l) != exp) bad(seed, "reload", "loaded ${snapshot(l)} expected $exp")
        }

    @Test
    fun invalidLoadProperty() =
        loop(SEED_LOAD) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            var expEt = 15
            var etDesc = "missing"
            var capped = false
            var kind = rng.intIn(0, 2)
            if (kind == 0) {
                val n = rng.intIn(1, 60)
                store.data["etLen"] = Stored.Int(n)
                expEt = if (n < 45) n else 45
                capped = n > 45
                etDesc = "Int $n"
            } else if (kind == 1) {
                val b = badEtLength(rng, 60)
                store.put("etLen", b)
                etDesc = "bad ${describe(b)}"
            }
            var expKo = false
            var koDesc = "missing"
            kind = rng.intIn(0, 2)
            if (kind == 0) {
                val b = rng.bool()
                store.data["knockout"] = Stored.Bool(b)
                expKo = b
                koDesc = "Boolean $b"
            } else if (kind == 1) {
                val b = badKnockout(rng)
                store.put("knockout", b)
                koDesc = "bad ${describe(b)}"
            }
            val s = SettingsModel(store)
            s.load()
            if (s.etLength() != expEt) bad(seed, "etLen", "stored $etDesc loaded ${s.etLength()} expected $expEt")
            if (s.knockout() != expKo) bad(seed, "knockout", "stored $koDesc loaded ${s.knockout()} expected $expKo")
            if (store.writeCount != (if (capped) 1 else 0)) bad(seed, "writes", "stored $etDesc: load() wrote ${store.writeCount} values")
            if (capped && store.data["etLen"] != Stored.Int(45)) bad(seed, "stored", "stored $etDesc: etLen now ${store.data["etLen"]} expected 45")
        }

    @Test
    fun rejectedSetProperty() =
        loop(SEED_REJECT) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            val s = SettingsModel(store)
            s.load()
            val prev = rng.intIn(1, 45)
            if (!s.setEtLength(prev)) bad(seed, "seed-set", "setEtLength($prev) rejected")
            val failed = rng.bool()
            if (failed) {
                store.failWrites = true
                s.setKnockout(rng.bool())
            }
            val writes = store.writeCount
            val b = badEtLength(rng, 45)
            if (s.setEtLength(b)) bad(seed, "reject", "setEtLength(${describe(b)}) accepted")
            if (s.etLength() != prev) bad(seed, "keep", "after setEtLength(${describe(b)}) etLength ${s.etLength()} expected $prev")
            if (store.writeCount != writes) bad(seed, "no-write", "setEtLength(${describe(b)}) wrote ${store.writeCount - writes} values")
            if (s.lastWriteFailed() != failed) bad(seed, "flag", "lastWriteFailed ${s.lastWriteFailed()} expected $failed")
            if (store.data["etLen"] != Stored.Int(prev)) bad(seed, "stored", "stored etLen ${store.data["etLen"]} expected $prev")
        }

    @Test
    fun writeFailureProperty() =
        loop(SEED_FAIL_WRITE) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            val s = SettingsModel(store)
            s.load()
            val oldEt = rng.intIn(1, 45)
            val oldKo = rng.bool()
            if (!(s.setEtLength(oldEt) && s.setKnockout(oldKo)) || s.lastWriteFailed()) bad(seed, "seed-set", "seeding writes failed")
            store.failWrites = true
            val et = rng.intIn(1, 45)
            val ko = rng.bool()
            val writes = store.writeCount
            if (!s.setEtLength(et) || s.etLength() != et || !s.lastWriteFailed() || store.writeCount != writes + 1) {
                bad(seed, "etLen", "failed write of $et: etLength ${s.etLength()} flag ${s.lastWriteFailed()} writes ${store.writeCount - writes}")
            }
            if (!s.setKnockout(ko) || s.knockout() != ko || !s.lastWriteFailed() || store.writeCount != writes + 2) {
                bad(seed, "knockout", "failed write of $ko: knockout ${s.knockout()} flag ${s.lastWriteFailed()} writes ${store.writeCount - writes}")
            }
            store.failWrites = false
            val r = SettingsModel(store)
            r.load()
            if (r.etLength() != oldEt || r.knockout() != oldKo) {
                bad(seed, "reload", "loaded etLen ${r.etLength()} knockout ${r.knockout()} expected $oldEt $oldKo")
            }
            if (!s.setKnockout(!ko) || s.lastWriteFailed()) bad(seed, "clear", "successful write did not clear the flag")
        }

    @Test
    fun exampleDefaults() {
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        assertEquals(15, s.etLength())
        assertFalse(s.knockout(), "knockout should default to off")
        assertEquals(0, store.writeCount, "load() must not write")
    }

    @Test
    fun exampleBoundaries() {
        val vals = listOf(0, 1, 45, 46)
        val valid = listOf(false, true, true, false)
        val loads = listOf(15, 1, 45, 45)
        for (i in 0 until 4) {
            val v = vals[i]
            val store = FakeStore()
            val s = SettingsModel(store)
            s.load()
            s.setEtLength(20)
            val writes = store.writeCount
            val accepted = s.setEtLength(v)
            assertEquals(valid[i], accepted, "setEtLength($v)")
            assertEquals(if (valid[i]) v else 20, s.etLength(), "after setEtLength($v)")
            assertEquals(if (valid[i]) 1 else 0, store.writeCount - writes, "setEtLength($v) writes")
            val st = FakeStore()
            st.data["etLen"] = Stored.Int(v)
            val l = SettingsModel(st)
            l.load()
            assertEquals(loads[i], l.etLength(), "stored $v loaded")
            assertEquals(if (v == 46) 1 else 0, st.writeCount, "stored $v: load() writes")
            assertEquals(Stored.Int(if (v == 46) 45 else v), st.data["etLen"], "stored $v: etLen now")
        }
    }

    @Test
    fun exampleWrongTypes() {
        // 15.0 and "15" as on Garmin; plus a Long whose toInt() is 15 (Kotlin-only).
        for (v in listOf<Any>(15.0, "15", TWO_POW_32 + 15)) {
            val store = FakeStore()
            val s = SettingsModel(store)
            s.load()
            s.setEtLength(20)
            val writes = store.writeCount
            assertFalse(s.setEtLength(v), "setEtLength(${describe(v)}) accepted")
            assertEquals(20, s.etLength(), "after ${describe(v)}")
            assertEquals(writes, store.writeCount, "setEtLength(${describe(v)}) wrote")
            val st = FakeStore()
            st.put("etLen", v)
            st.put("knockout", v)
            val l = SettingsModel(st)
            l.load()
            assertEquals(15, l.etLength(), "stored ${describe(v)} loaded etLength")
            assertFalse(l.knockout(), "stored ${describe(v)} loaded knockout on")
        }
    }

    @Test
    fun exampleHalfLengthMax() {
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        assertTrue(s.setHalfLength(10))
        assertEquals(10, s.etLength(), "etLength after Half Length 10")
        assertTrue(s.setEtLength(10))
        assertFalse(s.setEtLength(11))
        assertEquals(10, s.etLength())
        val st = FakeStore()
        st.data["halfLen"] = Stored.Int(2)
        val l = SettingsModel(st)
        l.load()
        assertEquals(2, l.etLength(), "Half Length 2: etLength")
        assertEquals(1, st.writeCount, "load() writes")
        assertEquals(Stored.Int(2), st.data["etLen"])
        assertFalse(l.lastWriteFailed(), "lastWriteFailed after a good cap write")
        assertFalse(l.setEtLength(3), "setEtLength(3) accepted with Half Length 2")
    }

    @Test
    fun exampleRestartCap() {
        val st = FakeStore()
        st.data["etLen"] = Stored.Int(15)
        st.data["halfLen"] = Stored.Int(2)
        val s = SettingsModel(st)
        s.load()
        assertEquals(2, s.etLength())
        assertEquals(1, st.writeCount)
        assertEquals(Stored.Int(2), st.data["etLen"])
        assertTrue(s.setHalfLength(45))
        assertEquals(2, s.etLength(), "after Half Length 45")
        val writes = st.writeCount
        val r = SettingsModel(st)
        r.load()
        assertEquals(45, r.halfLength())
        assertEquals(2, r.etLength())
        assertEquals(writes, st.writeCount, "reload writes")
    }

    @Test
    fun halfLengthClampProperty() =
        loop(SEED_CLAMP) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            val s = SettingsModel(store)
            s.load()
            val half = rng.intIn(1, 60)
            val et = rng.intIn(1, half)
            if (!(s.setHalfLength(half) && s.setEtLength(et)) || s.lastWriteFailed()) {
                bad(seed, "seed-set", "Half Length $half ET Length $et rejected or failed")
            }
            val newHalf = rng.intIn(1, 60)
            val expEt = if (et < newHalf) et else newHalf
            val clamps = et > newHalf
            val failing = rng.intIn(0, 3) == 0
            store.failWrites = failing
            val writes = store.writeCount
            if (!s.setHalfLength(newHalf)) bad(seed, "set", "setHalfLength($newHalf) rejected")
            if (s.halfLength() != newHalf || s.etLength() != expEt) {
                bad(seed, "clamp", "et $et, Half Length $half -> $newHalf: halfLength ${s.halfLength()} etLength ${s.etLength()} expected $expEt")
            }
            val expWrites = if (clamps) 2 else 1
            if (store.writeCount - writes != expWrites) bad(seed, "writes", "wrote ${store.writeCount - writes} values, expected $expWrites")
            if (s.lastWriteFailed() != failing) bad(seed, "flag", "lastWriteFailed ${s.lastWriteFailed()} expected $failing")
            store.failWrites = false
            val expStored = if (failing) et else expEt
            if (store.data["etLen"] != Stored.Int(expStored)) bad(seed, "stored", "stored etLen ${store.data["etLen"]} expected $expStored")
            if (!failing) {
                val l = SettingsModel(store)
                l.load()
                if (l.halfLength() != newHalf || l.etLength() != expEt) {
                    bad(seed, "reload", "loaded halfLength ${l.halfLength()} etLength ${l.etLength()} expected $newHalf $expEt")
                }
            }
            if (!s.setHalfLength(60) || s.etLength() != expEt) bad(seed, "raise", "after Half Length 60 etLength ${s.etLength()} expected $expEt")
        }

    @Test
    fun loadCapProperty() =
        loop(SEED_LOAD_CAP) { seed ->
            val rng = Prng(seed)
            val store = FakeStore()
            var half = 45
            if (rng.intIn(0, 3) != 0) {
                half = rng.intIn(1, 60)
                store.data["halfLen"] = Stored.Int(half)
            }
            var et = 15
            var stored: Int? = null
            if (rng.intIn(0, 3) != 0) {
                et = rng.intIn(1, 60)
                stored = et
                store.data["etLen"] = Stored.Int(et)
            }
            val exp = if (et < half) et else half
            val caps = et > half
            val failing = rng.intIn(0, 4) == 0
            store.failWrites = failing
            val s = SettingsModel(store)
            s.load()
            if (s.halfLength() != half || s.etLength() != exp) {
                bad(seed, "load", "stored halfLen $half etLen $stored: loaded ${s.halfLength()} / ${s.etLength()} expected $exp")
            }
            val expWrites = if (caps) 1 else 0
            if (store.writeCount != expWrites) bad(seed, "writes", "stored halfLen $half etLen $stored: load() wrote ${store.writeCount}, expected $expWrites")
            if (s.lastWriteFailed() != (caps && failing)) bad(seed, "flag", "lastWriteFailed ${s.lastWriteFailed()} expected ${caps && failing}")
            val now = store.data["etLen"]
            val saved = caps && !failing
            val expNow = if (saved) Stored.Int(exp) else stored?.let { Stored.Int(it) }
            if (now != expNow) bad(seed, "stored", "stored halfLen $half etLen $stored: stored etLen now $now expected $expNow")
            if (saved) {
                val r = SettingsModel(store)
                r.load()
                if (r.etLength() != exp || store.writeCount != 1) bad(seed, "reload", "reload gave etLen ${r.etLength()} writes ${store.writeCount}")
            }
        }
}
