// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/SettingsValidationPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/SettingsValidationPropertyTest.mc.
// Feature: futbol-activity-tracker, Property 11: Settings validation
// For any value passed to setHalfLength, setNumPeriods (with any minAllowed) or setPosition,
// the setter accepts $0 iff $0 is an Int (Monkey C Number) in range (numPeriods: max(1,
// minAllowed)...4); an accepted value is applied and written (a Half Length below the ET Length
// also lowers and writes etLen); a rejected value changes nothing and writes nothing.
// **Validates: Requirements 8.1, 8.2, 11.1 (futbol-activity-tracker)**
//
// Values: Int, Float, Int64, String, Bool and nil, as on Garmin.
final class SettingsValidationPropertyTests: XCTestCase {


    private final class Gen {


        var value: Any?


        var isNum: Bool!


        init(_ value: Any?, _ isNum: Bool) {


            self.value = value


            self.isNum = isNum


        }


        convenience init(value: Any?, isNum: Bool) {


            self.init(value, isNum)


        }


    }
    private func genInt(_ rng: Prng, _ lo: Int, _ hi: Int) -> Int { return { () in switch rng.intIn(0, 5) {
            case 0:
                return rng.intIn(lo, hi)
            case 1:
                return ((rng.bool()) ? lo : hi)
            case 2:
                return ((rng.bool()) ? lo - 1 : hi + 1)
            case 3:
                return lo - rng.intIn(1, 1000)
            case 4:
                return hi + rng.intIn(1, 1000)
            default:
                return rng.pick([0, -1, Int(Int32.max), Int(Int32.min)])
        } }() }

    private func genValue(_ rng: Prng, _ lo: Int, _ hi: Int) -> Gen {
        var n = genInt(rng, lo, hi)
        return { () in switch rng.intIn(0, 8) {
            case 0, 1, 2, 3:
                return Gen(n, true)
            case 4:
                return Gen(n.toFloat(), false)
            case 5:
                return Gen(n.toLong(), false)
            case 6:
                return Gen(n.description, false)
            case 7:
                return Gen(rng.bool(), false)
            default:
                return Gen(nil, false)
        } }()
    }

    private func checkStep(_ seed: Int, _ step: Int, _ rng: Prng, _ store: FakeStore, _ model: SettingsModel) {
        var field = rng.intIn(0, 2)
        var lo: Int
        var hi: Int
        var key: String
        var minAllowed = 0
        var before: Int
        switch field {
            case 0:
                lo = 1
                hi = 60
                key = "halfLen"
                before = model.halfLength()
            case 1:
                minAllowed = rng.intIn(-3, 6)
                lo = ((minAllowed > 1) ? minAllowed : 1)
                hi = 4
                key = "numPeriods"
                before = model.numPeriods()
            default:
                lo = 0
                hi = 4
                key = "position"
                before = model.position()
        }
        var g = genValue(rng, ((lo <= hi) ? lo : 1), hi)
        var expectOk = g.isNum && (g.value as! Int) >= lo && (g.value as! Int) <= hi
        var writesBefore = store.writeCount
        var etBefore = model.etLength()
        var ok: Bool
        var after: Int
        var name: String
        switch field {
            case 0:
                ok = model.setHalfLength(g.value)
                after = model.halfLength()
                name = "setHalfLength(\(ks(describe(g.value))))"
            case 1:
                ok = model.setNumPeriods(g.value, minAllowed)
                after = model.numPeriods()
                name = "setNumPeriods(\(ks(describe(g.value))), \(ks(minAllowed)))"
            default:
                ok = model.setPosition(g.value)
                after = model.position()
                name = "setPosition(\(ks(describe(g.value))))"
        }
        func bad(_ msg: String) -> Void { return fail("Property 11 failed: seed=\(ks(seed)) step=\(ks(step)) op=\(ks(name)): \(ks(msg))") }
        if ok != expectOk { bad("returned \(ks(ok)), expected \(ks(expectOk))") }
        if (expectOk) {
            var n = g.value as! Int
            if after != n { bad("accepted but getter is \(ks(after))") }
            var clamp = field == 0 && etBefore > n
            if (store.writeCount != writesBefore + (((clamp) ? 2 : 1)) || store.data[key] != sInt(n)) {
                bad("accepted but store not written")
            }
            var expEt = ((clamp) ? n : etBefore)
            if (model.etLength() != expEt || (clamp && store.data["etLen"] != sInt(n))) {
                bad("etLength \(ks(model.etLength())) expected \(ks(expEt))")
            }
        } else {
            if after != before { bad("rejected but value changed \(ks(before)) -> \(ks(after))") }
            if store.writeCount != writesBefore || model.etLength() != etBefore { bad("rejected but store was written") }
        }
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var store = FakeStore()
        var model = SettingsModel(store)
        model.load()
        for step in 0..<STEPS { checkStep(seed, step, rng, store, model) }
    }

        func testSettingsValidationProperty() {
        var runs = 0
        for i in 0..<ITERATIONS {
            runSeed(SEED_BASE + i)
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 150
private let STEPS = 12
private let SEED_BASE = 1100

