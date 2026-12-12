// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsRoundTripPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsRoundTripPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 12: Settings round-trip
// For any sequence of valid and invalid setter calls on a working store, the model equals the
// expected settings after every step (invalid calls change nothing, a Half Length below the ET
// Length lowers $0), and a fresh model loaded from the same store gives the same settings.
// **Validates: Requirements 8.3, 9.6, 11.2 (futbol-activity-tracker); 6.6 (multi-platform-watch-apps)**
//
// Differences from Garmin: no remindOff (Garmin-only); its op (8, dismissReminder) is replaced
// by a maxHr op (a valid value, Off, or a rejected value), so the snapshot carries maxHr in
// place of remindOff. The two Garmin functions (fresh store, reload rounds) stay two tests.
final class SettingsRoundTripPropertyTests: XCTestCase {


    // halfLen, numPeriods, position, scoreOn, maxHr, clockDown, etLen, knockout
    private func defaults() -> [Any?] { return [45, 2, 0, true, nil, true, 15, false] }

    private func snapshot(_ m: SettingsModel) -> [Any?] { return [m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.maxHr(), m.clockDown(), m.etLength(), m.knockout()] }

    private func describeSnap(_ a: [Any?]) -> String { return "halfLen=\(ks(a[0])) numPeriods=\(ks(a[1])) position=\(ks(a[2])) scoreOn=\(ks(a[3])) maxHr=\(ks(a[4])) clockDown=\(ks(a[5])) etLen=\(ks(a[6])) knockout=\(ks(a[7]))" }

    private func badNumber(_ rng: Prng, _ lo: Int, _ hi: Int) -> Any? { return { () in switch rng.intIn(0, 5) {
            case 0:
                return lo - rng.intIn(1, 100)
            case 1:
                return hi + rng.intIn(1, 100)
            case 2:
                return rng.intIn(lo, hi).toFloat()
            case 3:
                return rng.intIn(lo, hi).description
            case 4:
                return rng.intIn(lo, hi).toLong()
            default:
                return nil
        } }() }

    // Returns an error text, or nil.
    private func step(_ rng: Prng, _ m: SettingsModel, _ exp: inout [Any?]) -> String? {
        switch rng.intIn(0, 11) {
            case 0:
                var v = rng.intIn(1, 60)
                if !m.setHalfLength(v) { return "setHalfLength(\(ks(v))) rejected" }
                exp[0] = v
                if (exp[6] as! Int) > v { exp[6] = v }
            case 1:
                var bad = badNumber(rng, 1, 60)
                if m.setHalfLength(bad) { return "setHalfLength(\(ks(describe(bad)))) accepted" }
            case 2:
                var min = rng.intIn(0, 4)
                var lo = ((min > 1) ? min : 1)
                var v = rng.intIn(lo, 4)
                if !m.setNumPeriods(v, min) { return "setNumPeriods(\(ks(v)), \(ks(min))) rejected" }
                exp[1] = v
            case 3:
                var min = rng.intIn(2, 4)
                var bad = ((rng.bool()) ? rng.intIn(1, min - 1) : badNumber(rng, 1, 4))
                if m.setNumPeriods(bad, min) { return "setNumPeriods(\(ks(describe(bad))), \(ks(min))) accepted" }
            case 4:
                var v = rng.intIn(0, 4)
                if !m.setPosition(v) { return "setPosition(\(ks(v))) rejected" }
                exp[2] = v
            case 5:
                var bad = badNumber(rng, 0, 4)
                if m.setPosition(bad) { return "setPosition(\(ks(describe(bad)))) accepted" }
            case 6:
                var b = rng.bool()
                if !m.setScoreEnabled(b) { return "setScoreEnabled(\(ks(b))) rejected" }
                exp[3] = b
            case 7:
                var b = rng.bool()
                if !m.setClockDown(b) { return "setClockDown(\(ks(b))) rejected" }
                exp[5] = b
            case 9:
                var v = rng.intIn(1, exp[0] as! Int)
                if !m.setEtLength(v) { return "setEtLength(\(ks(v))) rejected" }
                exp[6] = v
            case 10:
                var bad = badNumber(rng, 1, exp[0] as! Int)
                if m.setEtLength(bad) { return "setEtLength(\(ks(describe(bad)))) accepted" }
            case 11:
                var b = rng.bool()
                if !m.setKnockout(b) { return "setKnockout(\(ks(b))) rejected" }
                exp[7] = b
            default:
                // op 8: maxHr (replaces Garmin dismissReminder)
                switch rng.intIn(0, 2) {
                    case 0:
                        var v = rng.intIn(100, 230)
                        if !m.setMaxHr(v) { return "setMaxHr(\(ks(v))) rejected" }
                        exp[4] = v
                    case 1:
                        if !m.setMaxHr(nil) { return "setMaxHr(nil) rejected" }
                        exp[4] = nil
                    default:
                        var bad = badNumber(rng, 100, 230) ?? (TWO_POW_32 + 185)
                        if m.setMaxHr(bad) { return "setMaxHr(\(ks(describe(bad)))) accepted" }
                }
        }
        if m.lastWriteFailed() { return "write failed on FakeStore" }
        return nil
    }

    private func runSequence(_ seed: Int, _ rng: Prng, _ store: FakeStore, _ m: SettingsModel, _ exp: inout [Any?]) {
        var n = rng.intIn(1, MAX_STEPS)
        for s in 0..<n {
            var err = step(rng, m, &exp)
            if err != nil { fail("Property 12 failed: seed=\(ks(seed)) step=\(ks(s)): \(ks(err))") }
            if (snapshot(m) != exp) {
                fail("Property 12 failed: seed=\(ks(seed)) step=\(ks(s)): model \(ks(describeSnap(snapshot(m)))) expected \(ks(describeSnap(exp)))")
            }
        }
        var r = SettingsModel(store)
        r.load()
        var got = snapshot(r)
        if (got != exp) {
            fail("Property 12 failed: seed=\(ks(seed)) step=reload after \(ks(n)) steps: loaded \(ks(describeSnap(got))) expected \(ks(describeSnap(exp)))")
        }
    }

        func testSettingsRoundTripPropertyFresh() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_FRESH + itv
            var rng = Prng(seed)
            var store = FakeStore()
            var m = SettingsModel(store)
            m.load()
            var d0 = defaults()
            runSequence(seed, rng, store, m, &d0)
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

        func testSettingsRoundTripPropertyReload() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_RELOAD + itv
            var rng = Prng(seed)
            var store = FakeStore()
            var exp = defaults()
            var rounds = rng.intIn(2, 3)
            for round in 0..<rounds {
                var m = SettingsModel(store)
                m.load()
                if (snapshot(m) != exp) {
                    fail("Property 12 failed: seed=\(ks(seed)) step=load round \(ks(round)): loaded \(ks(describeSnap(snapshot(m)))) expected \(ks(describeSnap(exp)))")
                }
                runSequence(seed, rng, store, m, &exp)
            }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 150
private let SEED_FRESH = 1200
private let SEED_RELOAD = 1200000
private let MAX_STEPS = 20

