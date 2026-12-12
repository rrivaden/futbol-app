// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsMaxHrTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// New on Wear OS and watchOS (no Garmin counterpart): the Max HR setting (design "Settings keys":
// `maxHr` Int 100...230, absent: Off; Requirement 6.3). Off is stored as sInt(0), which is
// out of range and so loads as! Off, like an absent key.
final class SettingsMaxHrTests: XCTestCase {
    private func loaded(_ store: FakeStore = FakeStore()) -> SettingsModel { return SettingsModel(store).also { $0.load() } }

        func testDefaultIsOff() {
        var store = FakeStore()
        var s = loaded(store)
        assertNull(s.maxHr())
        assertEquals(0, store.writeCount, "load() must not write maxHr")
    }

        func testRangeBoundaries() {
        for (v, ok) in [(99, false), (100, true), (185, true), (230, true), (231, false), (0, false), (-185, false)] {
            var store = FakeStore()
            var s = loaded(store)
            s.setMaxHr(150)
            var writes = store.writeCount
            assertEquals(ok, s.setMaxHr(v), "setMaxHr(\(ks(v)))")
            assertEquals(((ok) ? v : 150), s.maxHr(), "after setMaxHr(\(ks(v)))")
            assertEquals(((ok) ? 1 : 0), store.writeCount - writes, "setMaxHr(\(ks(v))) writes")
            assertEquals(sInt(((ok) ? v : 150)), store.data["maxHr"])
        }
    }

        func testWrongTypesRejected() {
        var store = FakeStore()
        var s = loaded(store)
        assertTrue(s.setMaxHr(185))
        var writes = store.writeCount
        for v in [Int64(185), TWO_POW_32 + 185, 185.0, 185.0, "185", true] {
            assertFalse(s.setMaxHr(v), "setMaxHr(\(ks(describe(v)))) accepted")
            assertEquals(185, s.maxHr(), "after \(ks(describe(v)))")
        }
        assertEquals(writes, store.writeCount, "rejected values must not write")
    }

        func testNullSetsOff() {
        var store = FakeStore()
        var s = loaded(store)
        assertTrue(s.setMaxHr(185))
        assertTrue(s.setMaxHr(nil))
        assertNull(s.maxHr())
        assertEquals(sInt(SettingsModel.maxHrOffStored), store.data["maxHr"])
        assertFalse(s.lastWriteFailed())
    }

        func testPersistence() {
        var store = FakeStore()
        var s = loaded(store)
        assertTrue(s.setMaxHr(185))
        assertEquals(185, loaded(store).maxHr(), "185 round-trips")
        assertTrue(s.setMaxHr(nil))
        assertNull(loaded(store).maxHr(), "Off round-trips")
        assertTrue(s.setMaxHr(230))
        assertEquals(230, loaded(store).maxHr())
    }

        func testInvalidStoredValuesLoadOff() {
        var bad: [Any] = [99, 231, 0, -1, Int64(185), TWO_POW_32 + 185, 185.0, "185", true]
        for v in bad {
            var store = FakeStore()
            store.put("maxHr", v)
            var s = loaded(store)
            assertNull(s.maxHr(), "stored \(ks(describe(v))) loaded \(ks(s.maxHr()))")
            assertEquals(0, store.writeCount, "stored \(ks(describe(v))): load() must not write")
        }
        for v in [100, 185, 230] {
            var store = FakeStore()
            store.data["maxHr"] = sInt(v)
            assertEquals(v, loaded(store).maxHr())
        }
    }

        func testWriteFailureKeepsValueForThisRun() {
        var store = FakeStore()
        var s = loaded(store)
        assertTrue(s.setMaxHr(170))
        store.failWrites = true
        assertTrue(s.setMaxHr(190))
        assertEquals(190, s.maxHr())
        assertTrue(s.lastWriteFailed())
        store.failWrites = false
        assertEquals(170, loaded(store).maxHr(), "reload gives the last stored value")
    }

        func testThrowingReadLoadsOff() {
        var store = FakeStore()
        store.data["maxHr"] = sInt(185)
        store.throwOnRead = true
        assertNull(loaded(store).maxHr())
    }
}
