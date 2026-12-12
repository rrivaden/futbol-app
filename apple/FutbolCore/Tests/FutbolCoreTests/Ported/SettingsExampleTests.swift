// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsExampleTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsExampleTest.mc (futbol-activity-tracker task 4.7).
// Validates: Requirements 4.1, 8.3 of futbol-activity-tracker.
// Not ported: settingsExampleDismissReminderWriteFailure and the remindOff checks
// (`remindOff` is Garmin-only, design "Settings keys").
final class SettingsExampleTests: XCTestCase {
    // A loaded model on an empty store whose writes all fail.
    private func failingModel(_ store: FakeStore) -> SettingsModel {
        var s = SettingsModel(store)
        s.load()
        store.failWrites = true
        return s
    }

    // Common post-conditions of a failed write: flag set, one write attempted, nothing stored.
    private func checkFailedWrite(_ s: SettingsModel, _ store: FakeStore, _ key: String) {
        assertTrue(s.lastWriteFailed(), "\(ks(key)): lastWriteFailed() should be true")
        assertEquals(1, store.writeCount, "\(ks(key)): write attempts")
        assertFalse(store.data.keys.contains(key), "\(ks(key)): failed write must not store a value")
    }

        func testEmptyStoreDefaults() {
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        assertEquals(45, s.halfLength())
        assertEquals(2, s.numPeriods())
        assertEquals(0, s.position())
        assertTrue(s.scoreEnabled())
        assertTrue(s.clockDown())
        assertEquals(15, s.etLength())
        assertFalse(s.knockout())
        assertNull(s.maxHr(), "maxHr (defaults, Off)")
        assertFalse(s.lastWriteFailed())
        assertEquals(0, store.writeCount, "load() must not write")
    }

        func testHalfLengthWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        assertTrue(s.setHalfLength(20))
        assertEquals(20, s.halfLength())
        checkFailedWrite(s, store, "halfLen")
    }

        func testNumPeriodsWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        assertTrue(s.setNumPeriods(4, 1))
        assertEquals(4, s.numPeriods())
        checkFailedWrite(s, store, "numPeriods")
    }

        func testPositionWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        assertTrue(s.setPosition(3))
        assertEquals(3, s.position())
        checkFailedWrite(s, store, "position")
    }

        func testScoreEnabledWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        assertTrue(s.setScoreEnabled(false))
        assertFalse(s.scoreEnabled())
        checkFailedWrite(s, store, "scoreOn")
    }

        func testClockDownWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        assertTrue(s.setClockDown(true))
        assertTrue(s.clockDown())
        checkFailedWrite(s, store, "clockDown")
    }

    // The flag reflects the most recent write: a later successful write clears $0.
        func testSuccessClearsWriteFailure() {
        var store = FakeStore()
        var s = failingModel(store)
        s.setHalfLength(10)
        assertTrue(s.lastWriteFailed(), "flag should be set after failed write")
        store.failWrites = false
        assertTrue(s.setPosition(2))
        assertFalse(s.lastWriteFailed(), "successful write should clear the flag")
        assertEquals(sInt(2), store.data["position"])
    }

    // After failed writes, a fresh load gives the previously stored values, not the in-memory ones.
        func testReloadAfterFailedWrite() {
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        var ok = s.setHalfLength(30) && s.setNumPeriods(3, 1) && s.setPosition(1) && s.setScoreEnabled(false)
        assertTrue(ok && !s.lastWriteFailed(), "seeding writes should succeed")
        store.failWrites = true
        s.setHalfLength(10)
        s.setNumPeriods(4, 1)
        s.setPosition(4)
        s.setScoreEnabled(true)
        assertTrue(s.halfLength() == 10 && s.numPeriods() == 4 && s.position() == 4 && s.scoreEnabled())
        var r = SettingsModel(store)
        r.load()
        assertEquals(30, r.halfLength())
        assertEquals(3, r.numPeriods())
        assertEquals(1, r.position())
        assertFalse(r.scoreEnabled())
        assertFalse(r.lastWriteFailed(), "fresh model should not report a failed write")
    }

    // Kotlin-only (design "Ports"): a store that throws on read loads the defaults; a store
    // that throws on write counts as a failed write.
        func testUnreadableStore() {
        var store = FakeStore()
        store.data["halfLen"] = sInt(30)
        store.throwOnRead = true
        var s = SettingsModel(store)
        s.load()
        assertEquals(45, s.halfLength())
        assertEquals(15, s.etLength())
        // Swift ports do not throw (design "Ports"): a failing store returns false from set.
        let throwing = FakeStore()
        throwing.failWrites = true
        var t = SettingsModel(throwing)
        t.load()
        assertTrue(t.setHalfLength(20))
        assertEquals(20, t.halfLength())
        assertTrue(t.lastWriteFailed())
    }

    // Kotlin-only (design "Ports", vector settings.json "Int64 beyond 32 bits"): a Int64 is a wrong
    // type for every numeric setter and in the store, never truncated (4294967326.toInt() is 30).
        func testLongIsRejectedNotTruncated() {
        var big = TWO_POW_32 + 30
        assertEquals(30, Int(Int32(truncatingIfNeeded: big)))
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        assertFalse(s.setHalfLength(big))
        assertFalse(s.setNumPeriods(TWO_POW_32 + 3, 1))
        assertFalse(s.setPosition(TWO_POW_32 + 3))
        assertFalse(s.setEtLength(TWO_POW_32 + 10))
        assertFalse(s.setMaxHr(TWO_POW_32 + 185))
        assertFalse(s.setHalfLength(Int64(30)))
        assertEquals(0, store.writeCount)
        assertEquals(45, s.halfLength())
        var st = FakeStore()
        st.data["halfLen"] = Stored.long(big)
        st.data["etLen"] = Stored.long(TWO_POW_32 + 10)
        var l = SettingsModel(st)
        l.load()
        assertEquals(45, l.halfLength())
        assertEquals(15, l.etLength())
    }

    // Kotlin-only: the Bool setters take Any? and reject non-Booleans with no write.
        func testBooleanSettersRejectWrongTypes() {
        var store = FakeStore()
        var s = SettingsModel(store)
        s.load()
        for v in [nil, 0, 1, "true", 1.0, Int64(1)] {
            assertFalse(s.setScoreEnabled(v), "setScoreEnabled(\(ks(describe(v))))")
            assertFalse(s.setClockDown(v), "setClockDown(\(ks(describe(v))))")
            assertFalse(s.setKnockout(v), "setKnockout(\(ks(describe(v))))")
        }
        assertEquals(0, store.writeCount)
        assertTrue(s.scoreEnabled() && s.clockDown() && !s.knockout())
    }
}
