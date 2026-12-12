// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsMaxHrPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// New on Wear OS and watchOS (no Garmin counterpart).
//
// Feature: multi-platform-watch-apps, Property 4: Settings round-trip with Max HR
// All keys including maxHr round-trip; invalid stored values load defaults.
// **Validates: Requirements 6.3, 6.6**
//
// Part 1 sets random valid values for every key (maxHr a value in 100...230 or Off) and reloads
// from the same store. Part 2 stores, per key, a valid value or an invalid one (missing, out of
// range, Int64 beyond 32 bits, Double, Text, wrong Bool/Int) and checks load() against a reference.
final class SettingsMaxHrPropertyTests: XCTestCase {


    private func snapshot(_ m: SettingsModel) -> [Any?] { return [m.halfLength(), m.numPeriods(), m.position(), m.scoreEnabled(), m.clockDown(), m.etLength(), m.knockout(), m.maxHr()] }

        func testRoundTripProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_ROUND_TRIP + itv
            var rng = Prng(seed)
            var store = FakeStore()
            var m = SettingsModel(store)
            m.load()
            var half = rng.intIn(1, 60)
            var maxHr: Int? = ((rng.intIn(0, 3) == 0) ? nil : rng.intIn(100, 230))
            var exp: [Any?] = [half, rng.intIn(1, 4), rng.intIn(0, 4), rng.bool(), rng.bool(), rng.intIn(1, half), rng.bool(), maxHr]
            if rng.bool() { m.setMaxHr(rng.intIn(100, 230)) }// an earlier value that the later set replaces
            var ok =
                m.setHalfLength(exp[0]) && m.setNumPeriods(exp[1], 1) && m.setPosition(exp[2]) && m.setScoreEnabled(exp[3]) &&
                    m.setClockDown(exp[4]) && m.setEtLength(exp[5]) && m.setKnockout(exp[6]) && m.setMaxHr(exp[7])
            if !ok || m.lastWriteFailed() { fail("Property 4 failed: seed=\(ks(seed)) step=set: a valid setter was rejected or failed for \(ks(exp))") }
            var r = SettingsModel(store)
            r.load()
            if snapshot(r) != exp { fail("Property 4 failed: seed=\(ks(seed)) step=reload: loaded \(ks(snapshot(r))) expected \(ks(exp))") }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

    // A stored value for an Int key in lo...hi: (value or nil for absent, valid).
    private func genInt(_ rng: Prng, _ lo: Int, _ hi: Int) -> (Any?, Bool) {
        var n = rng.intIn(lo, hi)
        return { () in switch rng.intIn(0, 7) {
            case 0, 1, 2:
                return (n, true)
            case 3:
                return (nil, false)
            case 4:
                return ((((rng.bool()) ? lo - rng.intIn(1, 1000) : hi + rng.intIn(1, 1000))), false)
            case 5:
                return ((((rng.bool()) ? TWO_POW_32 + n : n.toLong())), false)
            case 6:
                return (n.toDouble(), false)
            default:
                return ((((rng.bool()) ? n.description : rng.bool())), false)
        } }()
    }

    private func genBool(_ rng: Prng) -> (Any?, Bool) { return { () in switch rng.intIn(0, 4) {
            case 0, 1:
                return (rng.bool(), true)
            case 2:
                return (nil, false)
            case 3:
                return (rng.intIn(0, 1), false)
            default:
                return ((rng.bool()) ? "true" as Any : 1.0 as Any, false)
        } }() }

        func testInvalidStoredValuesLoadDefaultsProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_LOAD + itv
            var rng = Prng(seed)
            var half = genInt(rng, 1, 60)
            var periods = genInt(rng, 1, 4)
            var pos = genInt(rng, 0, 4)
            var score = genBool(rng)
            var down = genBool(rng)
            var et = genInt(rng, 1, 60)
            var ko = genBool(rng)
            var hr = genInt(rng, 100, 230)
            var store = FakeStore()
            store.put("halfLen", half.0)
            store.put("numPeriods", periods.0)
            store.put("position", pos.0)
            store.put("scoreOn", score.0)
            store.put("clockDown", down.0)
            store.put("etLen", et.0)
            store.put("knockout", ko.0)
            store.put("maxHr", hr.0)
            func pick(_ g: (Any?, Bool), _ d: Any?) -> Any? { return ((g.1) ? g.0 : d) }
            var expHalf = pick(half, 45) as! Int
            var expEt = minOf(pick(et, 15) as! Int, expHalf)
            var exp: [Any?] = [expHalf, pick(periods, 2), pick(pos, 0), pick(score, true), pick(down, true), expEt, pick(ko, false), pick(hr, nil)]
            var s = SettingsModel(store)
            s.load()
            if (snapshot(s) != exp) {
                fail(
                    "Property 4 failed: seed=\(ks(seed)) step=load: stored halfLen \(ks(describe(half.0))) numPeriods \(ks(describe(periods.0))) " +
                        "position \(ks(describe(pos.0))) scoreOn \(ks(describe(score.0))) clockDown \(ks(describe(down.0))) " +
                        "etLen \(ks(describe(et.0))) knockout \(ks(describe(ko.0))) maxHr \(ks(describe(hr.0))): loaded \(ks(snapshot(s))) expected \(ks(exp))",
                )
            }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 200
private let SEED_ROUND_TRIP = 4000
private let SEED_LOAD = 4500

