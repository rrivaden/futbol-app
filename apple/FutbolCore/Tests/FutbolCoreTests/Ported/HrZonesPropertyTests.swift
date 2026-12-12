// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/HrZonesPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/HrZonesPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 21: HR zone lookup
// For any ascending 6-element zone array and any hr, zoneFor returns z in 1...5 with
// zones[z-1] <= hr <= zones[z] (5 when above the top). It returns nil for hr < zones[0], a
// nil hr, or invalid zones.
// Validates: Requirements 3.3
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
final class HrZonesPropertyTests: XCTestCase {


    // Non-decreasing 6 values; about 1 in 4 steps is zero, so equal neighbours occur.
    private func genZones(_ rng: Prng) -> [Int] {
        var zones = MutableList(6) { _ in 0 }
        zones[0] = rng.intIn(40, 120)
        for i in 1..<6 {
            var step = ((rng.intIn(0, 3) == 0) ? 0 : rng.intIn(1, 30))
            zones[i] = zones[i - 1] + step
        }
        return zones
    }

    // hr below, inside, on a boundary, next to a boundary, or above the zones.
    private func genHr(_ rng: Prng, _ zones: [Int]) -> Int { return { () in switch rng.intIn(0, 4) {
        case 0:
            return zones[0] - rng.intIn(1, 50)
        case 1:
            return rng.intIn(zones[0], zones[5])
        case 2:
            return zones[rng.intIn(0, 5)]
        case 3:
            return zones[rng.intIn(0, 5)] + (((rng.bool()) ? 1 : -1))
        default:
            return zones[5] + rng.intIn(1, 60)
    } }() }

    // Wrong size (0...5 or 7...9) or a strictly decreasing pair.
    private func genInvalid(_ rng: Prng) -> [Int] {
        var base = genZones(rng)
        if (rng.bool()) {
            var size = ((rng.bool()) ? rng.intIn(0, 5) : rng.intIn(7, 9))
            var out = [Int]()
            for i in 0..<size { out.add(((i < 6) ? base[i] : base[5] + rng.intIn(0, 30) * (i - 5))) }
            return out
        }
        var k = rng.intIn(0, 4)
        base[k + 1] = base[k] - rng.intIn(1, 30)
        return base
    }

    private func fail21(_ seed: Int, _ step: String, _ msg: String) -> Void { return fail("Property 21 failed: seed=\(ks(seed)) step=\(ks(step)) op=zoneFor: \(ks(msg))") }

    private func runValidSeed(_ seed: Int) {
        var rng = Prng(seed)
        var zones = genZones(rng)
        var ctx = "zones \(ks(zones))"
        if !HrZones.isValid(zones) { fail21(seed, "isValid", "\(ks(ctx)) rejected") }
        if HrZones.zoneFor(nil, zones) != nil { fail21(seed, "nil-hr", "\(ks(ctx)) gave non-nil") }
        for j in 0..<5 {
            var hr = genHr(rng, zones)
            var step = "hr#\(ks(j))"
            var c = "\(ks(ctx)) hr \(ks(hr))"
            var z = HrZones.zoneFor(hr, zones)
            if (hr < zones[0]) {
                if z != nil { fail21(seed, step, "\(ks(c)) below zones[0] gave \(ks(z))") }
                continue
            }
            if z == nil || z < 1 || z > 5 { fail21(seed, step, "\(ks(c)) gave \(ks(z))") }
            if (hr > zones[5]) {
                if z != 5 { fail21(seed, step, "\(ks(c)) above top gave \(ks(z))") }
                continue
            }
            if !(zones[z - 1] <= hr && hr <= zones[z]) { fail21(seed, step, "\(ks(c)) outside zone \(ks(z))") }
            if z > 1 && hr <= zones[z - 1] { fail21(seed, step, "\(ks(c)) zone \(ks(z)) not lowest") }
        }
    }

    private func runInvalidSeed(_ iter: Int) {
        var seed = SEED_INVALID + iter
        var rng = Prng(seed)
        var zones = ((iter % 20 == 0) ? nil : genInvalid(rng))
        var ctx = "zones \(ks(zones))"
        if HrZones.isValid(zones) { fail21(seed, "isValid", "\(ks(ctx)) accepted") }
        for j in 0..<5 {
            var hr = rng.intIn(0, 250)
            var z = HrZones.zoneFor(hr, zones)
            if z != nil { fail21(seed, "hr#\(ks(j))", "\(ks(ctx)) hr \(ks(hr)) gave \(ks(z))") }
        }
    }

        func testHrZonesPropertyValid() {
        for itv in 0..<ITERATIONS { runValidSeed(SEED_VALID + itv) }
    }

        func testHrZonesPropertyInvalid() {
        for itv in 0..<ITERATIONS { runInvalidSeed(itv) }
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 200
private let SEED_VALID = 2100
private let SEED_INVALID = 2150000

