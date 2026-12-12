// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/UnitsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/UnitsPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 19: Void conversion
// For any m >= 0 and mps >= 0, metric conversion gives m/1000 km and mps*3.6 km/h, statute
// conversion gives m/1609.344 mi and mps*2.2369363 mph, within 1e-4 relative error. A nil
// input gives nil.
// **Validates: Requirements 3.9**
//
// Expected values use the literal factors of the property, not the Units.kt..contains(constants)
// Generated values are built as! Float, as on Garmin, then widened to Double.
final class UnitsPropertyTests: XCTestCase {


    private func close(_ got: Double?, _ expected: Double) -> Bool { return got != nil && abs(got! - expected) <= REL_TOL * abs(expected) + ABS_TOL }

    // Metres in [0, 200 km] with centimetre resolution; step 0 is 0.
    private func genMetres(_ rng: Prng, _ step: Int) -> Double { return if step == 0 { 0.0 } else { (rng.intIn(0, 20000000).toFloat() / 100.0).toDouble() } }

    // m/s in [0, 15] with 1e-5 resolution; step 0 is 0.
    private func genMps(_ rng: Prng, _ step: Int) -> Double { return if step == 0 { 0.0 } else { (rng.intIn(0, 1500000).toFloat() / 100000.0).toDouble() } }

    private func runDistanceSeed(_ seed: Int) {
        var rng = Prng(seed)
        for step in 0..<STEPS {
            var m = genMetres(rng, step)
            var km = Units.distance(m, UnitSystem.metric)
            var mi = Units.distance(m, UnitSystem.statute)
            if (!close(km, m / 1000.0) || !close(mi, m / 1609.344)) {
                fail("Property 19 failed: seed=\(ks(seed)) step=\(ks(step)) op=distance m=\(ks(m)) km=\(ks(km)) mi=\(ks(mi))")
            }
        }
    }

    private func runSpeedSeed(_ seed: Int) {
        var rng = Prng(seed)
        for step in 0..<STEPS {
            var mps = genMps(rng, step)
            var kmh = Units.speed(mps, UnitSystem.metric)
            var mph = Units.speed(mps, UnitSystem.statute)
            if (!close(kmh, mps * 3.6) || !close(mph, mps * 2.2369363)) {
                fail("Property 19 failed: seed=\(ks(seed)) step=\(ks(step)) op=speed mps=\(ks(mps)) kmh=\(ks(kmh)) mph=\(ks(mph))")
            }
        }
    }

        func testUnitsPropertyDistance() {
        for seed in 1...SEEDS { runDistanceSeed(seed) }
    }

        func testUnitsPropertySpeed() {
        for seed in 1...SEEDS { runSpeedSeed(seed) }
    }

        func testUnitsPropertyNull() {
        for seed in 1...SEEDS {
            var units = Prng(seed).pick(UnitSystem.allCases)
            if (Units.distance(nil, units) != nil || Units.speed(nil, units) != nil) {
                fail("Property 19 failed: seed=\(ks(seed)) step=0 op=nil units=\(ks(units))")
            }
        }
    }
}

// Hoisted from the Kotlin companion object.

private let SEEDS = 100
private let STEPS = 5
private let REL_TOL = 1e-4
private let ABS_TOL = 1e-9

