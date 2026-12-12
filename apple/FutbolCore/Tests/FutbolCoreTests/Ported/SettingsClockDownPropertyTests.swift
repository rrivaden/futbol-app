// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsClockDownPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsClockDownPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 2: Count down on by default (C4)
// A missing or non-Bool stored clockDown loads as true (count down), whatever the other keys.
// Feature: match-clock-and-labels-fix, Property 3: Stored Count down wins
// A stored Bool clockDown loads as stored and leaves the other keys' load rules unchanged;
// setClockDown(v) then a reload gives v and the same other settings.
// **Validates: Requirements 2.6 (Property 2); 3.5, 3.12 (Property 3) (match-clock-and-labels-fix)**
//
// Differences from Garmin: no remindOff (Garmin-only): its stored value is still drawn and put
// (noise) but not checked, and dismissReminder() is dropped from the round-trip. The Monkey C
// Array and Dictionary values have no `Stored` form; they are replaced by a Int64 beyond 32 bits.
final class SettingsClockDownPropertyTests: XCTestCase {


    private func anyValue(_ rng: Prng, _ lo: Int, _ hi: Int, _ boolKey: Bool) -> Any? { return { () in switch rng.intIn(0, 5) {
            case 0:
                return nil
            case 1:
                return ((boolKey) ? rng.bool() : rng.intIn(lo, hi))
            case 2:
                return ((boolKey) ? rng.intIn(0, 1) : hi + rng.intIn(1, 1000))
            case 3:
                return "x" + rng.intIn(0, 99)
            case 4:
                return rng.intIn(lo, hi).toFloat()
            default:
                return TWO_POW_32 + rng.intIn(lo, hi)
        } }() }

    private func badClockDown(_ rng: Prng) -> Any? { return { () in switch rng.intIn(0, 6) {
            case 0:
                return nil
            case 1:
                return rng.intIn(0, 1)
            case 2:
                return ((rng.bool()) ? "true" : "false")
            case 3:
                return rng.intIn(0, 1).toFloat()
            case 4:
                return rng.intIn(0, 1).toLong()
            default:
                return TWO_POW_32 + 1
        } }() }

    private func refNum(_ v: Any?, _ lo: Int, _ hi: Int, _ dflt: Int) -> Int { if let n = v as? Int, n >= lo, n <= hi { return n }; return dflt }

    private func refBool(_ v: Any?, _ dflt: Bool) -> Bool { return (v as? Bool) ?? dflt }

    private func dump(_ s: SettingsModel) -> String { return "halfLen \(ks(s.halfLength())), numPeriods \(ks(s.numPeriods())), position \(ks(s.position())), scoreOn \(ks(s.scoreEnabled())), " +
            "clockDown \(ks(s.clockDown())), maxHr \(ks(s.maxHr()))" }

        func testSettingsClockDownDefaultEmpty() {
        var s = SettingsModel(FakeStore())
        s.load()
        assertTrue(s.clockDown(), "Property 2 failed: empty storage loaded clockDown() == false")
    }

        func testSettingsClockDownDefaultProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED + itv
            var rng = Prng(seed)
            var store = FakeStore()
            store.put("halfLen", anyValue(rng, 1, 60, false))
            store.put("numPeriods", anyValue(rng, 1, 4, false))
            store.put("position", anyValue(rng, 0, 4, false))
            store.put("scoreOn", anyValue(rng, 0, 1, true))
            store.put("remindOff", anyValue(rng, 0, 1, true))
            var cd = badClockDown(rng)
            store.put("clockDown", cd)
            var s = SettingsModel(store)
            s.load()
            if (!s.clockDown()) {
                fail("Property 2 failed: seed=\(ks(seed)) step=0: stored clockDown \(ks(describe(cd))) loaded false, expected true")
            }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

        func testSettingsClockDownStoredWinsProperty() {
        var runs = 0
        for itv in 0..<PRES_ITERATIONS {
            var seed = PRES_SEED + itv
            var rng = Prng(seed)
            var store = FakeStore()
            var hl = anyValue(rng, 1, 60, false)
            var np = anyValue(rng, 1, 4, false)
            var pos = anyValue(rng, 0, 4, false)
            var so = anyValue(rng, 0, 1, true)
            var ro = anyValue(rng, 0, 1, true)
            var b = rng.bool()
            store.put("halfLen", hl)
            store.put("numPeriods", np)
            store.put("position", pos)
            store.put("scoreOn", so)
            store.put("remindOff", ro)
            store.data["clockDown"] = Stored.bool(b)
            var s = SettingsModel(store)
            s.load()
            var ok =
                s.clockDown() == b &&
                    s.halfLength() == refNum(hl, 1, 60, 45) &&
                    s.numPeriods() == refNum(np, 1, 4, 2) &&
                    s.position() == refNum(pos, 0, 4, 0) &&
                    s.scoreEnabled() == refBool(so, true)
            if (!ok) {
                fail(
                    "Property 3 failed: seed=\(ks(seed)) step=0: stored clockDown \(ks(b)), halfLen \(ks(describe(hl))), numPeriods \(ks(describe(np))), " +
                        "position \(ks(describe(pos))), scoreOn \(ks(describe(so))) loaded \(ks(dump(s)))",
                )
            }
            runs += 1
        }
        assertEquals(PRES_ITERATIONS, runs)
    }

        func testSettingsClockDownRoundTripProperty() {
        var runs = 0
        for itv in 0..<PRES_ITERATIONS {
            var seed = PRES_SEED + 500 + itv
            var rng = Prng(seed)
            var store = FakeStore()
            store.data["clockDown"] = Stored.bool(rng.bool())
            if rng.bool() { store.data["remindOff"] = Stored.bool(rng.bool()) }
            var s = SettingsModel(store)
            s.load()
            var v = rng.bool()
            s.setClockDown(v)
            if rng.bool() { s.setHalfLength(rng.intIn(1, 60)) }
            if rng.bool() { s.setNumPeriods(rng.intIn(1, 4), 1) }
            if rng.bool() { s.setPosition(rng.intIn(0, 4)) }
            if rng.bool() { s.setScoreEnabled(rng.bool()) }
            var before = dump(s)
            var r = SettingsModel(store)
            r.load()
            var after = dump(r)
            if (r.clockDown() != v || before != after) {
                fail("Property 3 failed: seed=\(ks(seed)) step=reload: setClockDown(\(ks(v))); before reload \(ks(before)); after reload \(ks(after))")
            }
            runs += 1
        }
        assertEquals(PRES_ITERATIONS, runs)
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 200
private let SEED = 21000
private let PRES_ITERATIONS = 200
private let PRES_SEED = 31000

