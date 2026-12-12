// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsDefaultsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsDefaultsPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 13: Settings defaults on invalid storage
// For any store where each key is valid, missing, out of range or of the wrong type, load()
// gives the stored value when valid and the key's default otherwise; $0 writes only the capped
// etLen (extra-time-and-penalties Req 3.4).
// **Validates: Requirements 4.1, 8.4, 11.2 (futbol-activity-tracker)**
//
// Differences from Garmin: no remindOff key (Garmin-only). The Monkey C Array and Dictionary
// wrong types have no `Stored` form; they are replaced by a Int64 beyond 32 bits whose toInt()
// is the valid value (the truncation trap). maxHr is drawn last (after knockout), so the
// earlier draws match the Garmin sequence per seed.
final class SettingsDefaultsPropertyTests: XCTestCase {


    fileprivate final class Gen {


        var present: Bool!


        var valid: Bool!


        var value: Any?


        var desc: String!


        init(_ present: Bool = true, _ valid: Bool = false, _ value: Any? = nil, _ desc: String = "") {


            self.present = present


            self.valid = valid


            self.value = value


            self.desc = desc


        }


        convenience init(present: Bool = true, valid: Bool = false, value: Any? = nil, desc: String = "") {


            self.init(present, valid, value, desc)


        }


    }
    private func wrongType(_ rng: Prng, _ n: Int, _ boolKey: Bool) -> Gen {
        var kind = rng.intIn(0, ((boolKey) ? 7 : 6))
        return { () in switch kind {
            case 0:
                return Gen(value: n.toFloat(), desc: "Float \(ks(n))")
            case 1:
                return Gen(value: n.toLong(), desc: "Int64 \(ks(n))")
            case 2:
                return Gen(value: n.toDouble(), desc: "Double \(ks(n))")
            case 3:
                return Gen(value: n.description, desc: "String \"\(ks(n))\"")
            case 4:
                var b = rng.bool()
                return ((boolKey) ? Gen(value: ((b) ? "true" : "false"), desc: "String \"\(ks(b))\"") : Gen(value: b, desc: "Bool \(ks(b))"))
            case 5, 6:
                return Gen(value: TWO_POW_32 + n, desc: "Int64 \(ks(TWO_POW_32 + n))")
            default:
                var v = rng.intIn(0, 1)
                return Gen(value: v, desc: "Int \(ks(v))")
        } }()
    }

    private func genNumber(_ rng: Prng, _ lo: Int, _ hi: Int) -> Gen { return { () in switch rng.intIn(0, 3) {
            case K_VALID:
                var r = rng.intIn(0, 3)
                var n = ((r == 0) ? lo : ((r == 1) ? hi : rng.intIn(lo, hi)))
                return Gen(valid: true, value: n, desc: "Int \(ks(n))")
            case K_MISSING:
                return Gen(present: false, desc: "missing")
            case K_RANGE:
                var n =
                    { () in switch rng.intIn(0, 3) {
                        case 0:
                            return lo - 1
                        case 1:
                            return hi + 1
                        case 2:
                            return lo - rng.intIn(1, 100000)
                        default:
                            return hi + rng.intIn(1, 100000)
                    } }()
                return Gen(value: n, desc: "Int \(ks(n))")
            default:
                return wrongType(rng, rng.intIn(lo, hi), false)
        } }() }

    private func genBool(_ rng: Prng) -> Gen { return { () in switch rng.intIn(0, 2) {
            case 0:
                var b = rng.bool()
                return Gen(valid: true, value: b, desc: "Bool \(ks(b))")
            case 1:
                return Gen(present: false, desc: "missing")
            default:
                return wrongType(rng, rng.intIn(0, 60), true)
        } }() }



    private func check(_ seed: Int, _ step: String, _ cond: Bool, _ msg: () -> String) {
        if !cond { fail("Property 13 failed: seed=\(ks(seed)) step=\(ks(step)): \(ks(msg()))") }
    }

        func testSettingsDefaultsProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            runSeed(SEED + itv)
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var half = genNumber(rng, 1, 60)
        var periods = genNumber(rng, 1, 4)
        var pos = genNumber(rng, 0, 4)
        var score = genBool(rng)
        var remind = genBool(rng) // (drawn, keep) the Garmin sequence; stored as noise
        var down = genBool(rng)
        var et = genNumber(rng, 1, 60)
        var ko = genBool(rng)
        var maxHr = genNumber(rng, 100, 230)
        var store = FakeStore()
        store.put("halfLen", half)
        store.put("numPeriods", periods)
        store.put("position", pos)
        store.put("scoreOn", score)
        store.put("remindOff", remind)
        store.put("clockDown", down)
        store.put("etLen", et)
        store.put("knockout", ko)
        store.put("maxHr", maxHr)
        var s = SettingsModel(store)
        s.load()
        var exp = ((half.valid) ? half.value as! Int : 45)
        check(seed, "halfLen", s.halfLength() == exp) { "stored \(ks(half.desc)) loaded \(ks(s.halfLength())) expected \(ks(exp))" }
        exp = ((periods.valid) ? periods.value as! Int : 2)
        check(seed, "numPeriods", s.numPeriods() == exp) { "stored \(ks(periods.desc)) loaded \(ks(s.numPeriods())) expected \(ks(exp))" }
        exp = ((pos.valid) ? pos.value as! Int : 0)
        check(seed, "position", s.position() == exp) { "stored \(ks(pos.desc)) loaded \(ks(s.position())) expected \(ks(exp))" }
        var expB = ((score.valid) ? score.value as! Bool : true)
        check(seed, "scoreOn", s.scoreEnabled() == expB) { "stored \(ks(score.desc)) loaded \(ks(s.scoreEnabled())) expected \(ks(expB))" }
        expB = ((down.valid) ? down.value as! Bool : true)
        check(seed, "clockDown", s.clockDown() == expB) { "stored \(ks(down.desc)) loaded \(ks(s.clockDown())) expected \(ks(expB))" }
        exp = ((et.valid) ? et.value as! Int : 15)
        var capped = exp > s.halfLength()
        if capped { exp = s.halfLength() }
        check(seed, "etLen", s.etLength() == exp) { "stored \(ks(et.desc)) loaded \(ks(s.etLength())) expected \(ks(exp))" }
        expB = ((ko.valid) ? ko.value as! Bool : false)
        check(seed, "knockout", s.knockout() == expB) { "stored \(ks(ko.desc)) loaded \(ks(s.knockout())) expected \(ks(expB))" }
        var expHr = ((maxHr.valid) ? maxHr.value as! Int : nil)
        check(seed, "maxHr", s.maxHr() == expHr) { "stored \(ks(maxHr.desc)) loaded \(ks(s.maxHr())) expected \(ks(expHr))" }
        check(seed, "writes", store.writeCount == (((capped) ? 1 : 0)) && !s.lastWriteFailed()) {
            "load() wrote \(ks(store.writeCount)) values, expected \(ks(((capped) ? 1 : 0)))"
        }
        if (capped) {
            check(seed, "etLen-stored", store.data["etLen"] == sInt(exp)) { "stored etLen \(ks(store.data["etLen"])) expected the cap \(ks(exp))" }
        }
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 300
private let SEED = 1300
private let K_VALID = 0
private let K_MISSING = 1
private let K_RANGE = 2 // Int, out of range (numeric keys only)

// Kotlin extension functions.
extension FakeStore {
    fileprivate func put(_ key: String, _ g: SettingsDefaultsPropertyTests.Gen) {
        if g.present { data[key] = storedOf(g.value) ?? { error("present value is nil") }() }
    }
}
