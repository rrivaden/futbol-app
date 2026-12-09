package futbol.core

import futbol.core.testfakes.FakeStore
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/SettingsExampleTest.mc (futbol-activity-tracker task 4.7).
// Validates: Requirements 4.1, 8.3 of futbol-activity-tracker.
// Not ported: settingsExampleDismissReminderWriteFailure and the remindOff checks
// (`remindOff` is Garmin-only, design "Settings keys").
class SettingsExampleTest {
    // A loaded model on an empty store whose writes all fail.
    private fun failingModel(store: FakeStore): SettingsModel {
        val s = SettingsModel(store)
        s.load()
        store.failWrites = true
        return s
    }

    // Common post-conditions of a failed write: flag set, one write attempted, nothing stored.
    private fun checkFailedWrite(s: SettingsModel, store: FakeStore, key: String) {
        assertTrue(s.lastWriteFailed(), "$key: lastWriteFailed() should be true")
        assertEquals(1, store.writeCount, "$key: write attempts")
        assertFalse(store.data.containsKey(key), "$key: failed write must not store a value")
    }

    @Test
    fun emptyStoreDefaults() {
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        assertEquals(45, s.halfLength())
        assertEquals(2, s.numPeriods())
        assertEquals(0, s.position())
        assertTrue(s.scoreEnabled())
        assertTrue(s.clockDown())
        assertEquals(15, s.etLength())
        assertFalse(s.knockout())
        assertNull(s.maxHr(), "maxHr defaults to Off")
        assertFalse(s.lastWriteFailed())
        assertEquals(0, store.writeCount, "load() must not write")
    }

    @Test
    fun halfLengthWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        assertTrue(s.setHalfLength(20))
        assertEquals(20, s.halfLength())
        checkFailedWrite(s, store, "halfLen")
    }

    @Test
    fun numPeriodsWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        assertTrue(s.setNumPeriods(4, 1))
        assertEquals(4, s.numPeriods())
        checkFailedWrite(s, store, "numPeriods")
    }

    @Test
    fun positionWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        assertTrue(s.setPosition(3))
        assertEquals(3, s.position())
        checkFailedWrite(s, store, "position")
    }

    @Test
    fun scoreEnabledWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        assertTrue(s.setScoreEnabled(false))
        assertFalse(s.scoreEnabled())
        checkFailedWrite(s, store, "scoreOn")
    }

    @Test
    fun clockDownWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        assertTrue(s.setClockDown(true))
        assertTrue(s.clockDown())
        checkFailedWrite(s, store, "clockDown")
    }

    // The flag reflects the most recent write: a later successful write clears it.
    @Test
    fun successClearsWriteFailure() {
        val store = FakeStore()
        val s = failingModel(store)
        s.setHalfLength(10)
        assertTrue(s.lastWriteFailed(), "flag should be set after failed write")
        store.failWrites = false
        assertTrue(s.setPosition(2))
        assertFalse(s.lastWriteFailed(), "successful write should clear the flag")
        assertEquals(Stored.Int(2), store.data["position"])
    }

    // After failed writes, a fresh load gives the previously stored values, not the in-memory ones.
    @Test
    fun reloadAfterFailedWrite() {
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        val ok = s.setHalfLength(30) && s.setNumPeriods(3, 1) && s.setPosition(1) && s.setScoreEnabled(false)
        assertTrue(ok && !s.lastWriteFailed(), "seeding writes should succeed")
        store.failWrites = true
        s.setHalfLength(10)
        s.setNumPeriods(4, 1)
        s.setPosition(4)
        s.setScoreEnabled(true)
        assertTrue(s.halfLength() == 10 && s.numPeriods() == 4 && s.position() == 4 && s.scoreEnabled())
        val r = SettingsModel(store)
        r.load()
        assertEquals(30, r.halfLength())
        assertEquals(3, r.numPeriods())
        assertEquals(1, r.position())
        assertFalse(r.scoreEnabled())
        assertFalse(r.lastWriteFailed(), "fresh model should not report a failed write")
    }

    // Kotlin-only (design "Ports"): a store that throws on read loads the defaults; a store
    // that throws on write counts as a failed write.
    @Test
    fun throwingStore() {
        val store = FakeStore()
        store.data["halfLen"] = Stored.Int(30)
        store.throwOnRead = true
        val s = SettingsModel(store)
        s.load()
        assertEquals(45, s.halfLength())
        assertEquals(15, s.etLength())
        val throwing =
            object : KeyValueStore {
                override fun get(key: String): Stored? = null

                override fun set(key: String, value: Stored): Boolean = throw IllegalStateException("boom")
            }
        val t = SettingsModel(throwing)
        t.load()
        assertTrue(t.setHalfLength(20))
        assertEquals(20, t.halfLength())
        assertTrue(t.lastWriteFailed())
    }

    // Kotlin-only (design "Ports", vector settings.json "Long beyond 32 bits"): a Long is a wrong
    // type for every numeric setter and in the store, never truncated (4294967326.toInt() is 30).
    @Test
    fun longIsRejectedNotTruncated() {
        val big = TWO_POW_32 + 30
        assertEquals(30, big.toInt())
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        assertFalse(s.setHalfLength(big))
        assertFalse(s.setNumPeriods(TWO_POW_32 + 3, 1))
        assertFalse(s.setPosition(TWO_POW_32 + 3))
        assertFalse(s.setEtLength(TWO_POW_32 + 10))
        assertFalse(s.setMaxHr(TWO_POW_32 + 185))
        assertFalse(s.setHalfLength(30L))
        assertEquals(0, store.writeCount)
        assertEquals(45, s.halfLength())
        val st = FakeStore()
        st.data["halfLen"] = Stored.Long(big)
        st.data["etLen"] = Stored.Long(TWO_POW_32 + 10)
        val l = SettingsModel(st)
        l.load()
        assertEquals(45, l.halfLength())
        assertEquals(15, l.etLength())
    }

    // Kotlin-only: the Boolean setters take Any? and reject non-Booleans with no write.
    @Test
    fun booleanSettersRejectWrongTypes() {
        val store = FakeStore()
        val s = SettingsModel(store)
        s.load()
        for (v in listOf<Any?>(null, 0, 1, "true", 1.0, 1L)) {
            assertFalse(s.setScoreEnabled(v), "setScoreEnabled(${describe(v)})")
            assertFalse(s.setClockDown(v), "setClockDown(${describe(v)})")
            assertFalse(s.setKnockout(v), "setKnockout(${describe(v)})")
        }
        assertEquals(0, store.writeCount)
        assertTrue(s.scoreEnabled() && s.clockDown() && !s.knockout())
    }
}
