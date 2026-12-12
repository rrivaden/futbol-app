// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/HrZonesMaxHrPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// New on Wear OS and watchOS (no Garmin counterpart).
//
// Feature: multi-platform-watch-apps, Property 5: Zones from Max HR
// For every m in 100...230, fromMaxHr(m) equals [(50m+50)/100, (60m+50)/100, (70m+50)/100,
// (80m+50)/100, (90m+50)/100, m] (integer division, so round-half-up), the bounds are strictly
// ascending, and zoneFor(hr) on them is non-decreasing in hr, gives no zone below the first
// bound and zone 5 above m.
// **Validates: Requirements 6.3**
//
// Every m is checked exhaustively (131 values); hr is swept from 0 to m + 60 for each m. The
// seeded part draws extra random hr values per m so a failure logs a replayable seed.
final class HrZonesMaxHrPropertyTests: XCTestCase {


    private func expected(_ m: Int) -> [Int] { return [(50 * m + 50) / 100, (60 * m + 50) / 100, (70 * m + 50) / 100, (80 * m + 50) / 100, (90 * m + 50) / 100, m] }

    private func runM(_ m: Int) {
        var seed = SEED + m
        guard let zones = HrZones.fromMaxHr(m) else { fail("Property 5 failed: seed=\(ks(seed)) step=0 op=fromMaxHr m=\(ks(m)) gave nil"); return }
        if zones != expected(m) { fail("Property 5 failed: seed=\(ks(seed)) step=0 op=fromMaxHr m=\(ks(m)) gave \(ks(zones))") }
        for i in 0..<5 {
            if zones[i] >= zones[i + 1] { fail("Property 5 failed: seed=\(ks(seed)) step=0 op=ascending m=\(ks(m)) zones=\(ks(zones))") }
        }
        var prev = 0
        for hr in 0...m + 60 {
            var z = HrZones.zoneFor(hr, zones)
            var ctx = "seed=\(ks(seed)) step=\(ks(hr)) op=zoneFor m=\(ks(m)) hr=\(ks(hr)) z=\(ks(z))"
            if (hr < zones[0]) {
                if z != nil { fail("Property 5 failed: \(ks(ctx)) below first bound") }
                continue
            }
            if z == nil || z < prev { fail("Property 5 failed: \(ks(ctx)) not non-decreasing (prev \(ks(prev)))") }
            if hr > m && z != 5 { fail("Property 5 failed: \(ks(ctx)) above m") }
            prev = z!
        }
        var rng = Prng(seed)
        for step in 1...RANDOM_HR_PER_M {
            var hr = rng.intIn(0, 300)
            var z = HrZones.zoneFor(hr, zones)
            var want = ((hr < zones[0]) ? nil : (1...5).firstOrNull { hr <= zones[$0] } ?? 5)
            if z != want { fail("Property 5 failed: seed=\(ks(seed)) step=\(ks(step)) op=zoneFor m=\(ks(m)) hr=\(ks(hr)) z=\(ks(z)) want=\(ks(want))") }
        }
    }

        func testZonesFromMaxHr() {
        // The range of the property is 100...230 itself, not whatever the constants say.
        if (HrZones.maxHrMin != 100 || HrZones.maxHrMax != 230) {
            fail("Property 5 failed: Max HR range \(ks(HrZones.maxHrMin))..\(ks(HrZones.maxHrMax)), expected 100...230")
        }
        // The pins of the hrZones table vector.
        var pins = [100: [50, 60, 70, 80, 90, 100], 185: [93, 111, 130, 148, 167, 185], 230: [115, 138, 161, 184, 207, 230]]
        for (m, z) in pins { if HrZones.fromMaxHr(m) != z { fail("Property 5 failed: pin m=\(ks(m)) gave \(ks(HrZones.fromMaxHr(m)))") } }
        for m in 100...230 { runM(m) }
    }
}

// Hoisted from the Kotlin companion object.

private let SEED = 5000
private let RANDOM_HR_PER_M = 5

