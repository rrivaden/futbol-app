package futbol.core

import futbol.core.testfakes.FakeStore
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// New on Wear OS and watchOS (no Garmin counterpart): the Max HR setting (design "Settings keys":
// `maxHr` Int 100..230, absent = Off; Requirement 6.3). Off is stored as Stored.Int(0), which is
// out of range and so loads as Off, like an absent key.
class SettingsMaxHrTest {
    private fun loaded(store: FakeStore = FakeStore()): SettingsModel = SettingsModel(store).also { it.load() }

    @Test
    fun defaultIsOff() {
        val store = FakeStore()
        val s = loaded(store)
        assertNull(s.maxHr())
        assertEquals(0, store.writeCount, "load() must not write maxHr")
    }

    @Test
    fun rangeBoundaries() {
        for ((v, ok) in listOf(99 to false, 100 to true, 185 to true, 230 to true, 231 to false, 0 to false, -185 to false)) {
            val store = FakeStore()
            val s = loaded(store)
            s.setMaxHr(150)
            val writes = store.writeCount
            assertEquals(ok, s.setMaxHr(v), "setMaxHr($v)")
            assertEquals(if (ok) v else 150, s.maxHr(), "after setMaxHr($v)")
            assertEquals(if (ok) 1 else 0, store.writeCount - writes, "setMaxHr($v) writes")
            assertEquals(Stored.Int(if (ok) v else 150), store.data["maxHr"])
        }
    }

    @Test
    fun wrongTypesRejected() {
        val store = FakeStore()
        val s = loaded(store)
        assertTrue(s.setMaxHr(185))
        val writes = store.writeCount
        for (v in listOf<Any>(185L, TWO_POW_32 + 185, 185.0, 185.0f, "185", true)) {
            assertFalse(s.setMaxHr(v), "setMaxHr(${describe(v)}) accepted")
            assertEquals(185, s.maxHr(), "after ${describe(v)}")
        }
        assertEquals(writes, store.writeCount, "rejected values must not write")
    }

    @Test
    fun nullSetsOff() {
        val store = FakeStore()
        val s = loaded(store)
        assertTrue(s.setMaxHr(185))
        assertTrue(s.setMaxHr(null))
        assertNull(s.maxHr())
        assertEquals(Stored.Int(SettingsModel.MAX_HR_OFF_STORED), store.data["maxHr"])
        assertFalse(s.lastWriteFailed())
    }

    @Test
    fun persistence() {
        val store = FakeStore()
        val s = loaded(store)
        assertTrue(s.setMaxHr(185))
        assertEquals(185, loaded(store).maxHr(), "185 round-trips")
        assertTrue(s.setMaxHr(null))
        assertNull(loaded(store).maxHr(), "Off round-trips")
        assertTrue(s.setMaxHr(230))
        assertEquals(230, loaded(store).maxHr())
    }

    @Test
    fun invalidStoredValuesLoadOff() {
        val bad = listOf<Any>(99, 231, 0, -1, 185L, TWO_POW_32 + 185, 185.0, "185", true)
        for (v in bad) {
            val store = FakeStore()
            store.put("maxHr", v)
            val s = loaded(store)
            assertNull(s.maxHr(), "stored ${describe(v)} loaded ${s.maxHr()}")
            assertEquals(0, store.writeCount, "stored ${describe(v)}: load() must not write")
        }
        for (v in listOf(100, 185, 230)) {
            val store = FakeStore()
            store.data["maxHr"] = Stored.Int(v)
            assertEquals(v, loaded(store).maxHr())
        }
    }

    @Test
    fun writeFailureKeepsValueForThisRun() {
        val store = FakeStore()
        val s = loaded(store)
        assertTrue(s.setMaxHr(170))
        store.failWrites = true
        assertTrue(s.setMaxHr(190))
        assertEquals(190, s.maxHr())
        assertTrue(s.lastWriteFailed())
        store.failWrites = false
        assertEquals(170, loaded(store).maxHr(), "reload gives the last stored value")
    }

    @Test
    fun throwingReadLoadsOff() {
        val store = FakeStore()
        store.data["maxHr"] = Stored.Int(185)
        store.throwOnRead = true
        assertNull(loaded(store).maxHr())
    }
}
