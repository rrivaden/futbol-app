// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/FormatScoreLinePropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/FormatScoreLinePropertyTest.mc.
//
// Feature: extra-time-and-penalties, Property 15: Score line format
// For any Match score home, away (or nil when score tracking is off) and Shootout Score ph,
// pa in 0...30 (or nil when no Shootout), Format.scoreLine returns "home-away" with no
// Shootout, "home-away (ph-pa pen)" with both, "Pens ph-pa" with only a Shootout, and nil
// with neither. A pair counts only when both values are non-nil. The result is ASCII only.
// Validates: Requirements 7.3, 7.4
//
// Each iteration builds its own Prng from (base seed + iteration), so a logged seed replays.
final class FormatScoreLinePropertyTests: XCTestCase {


    // nil (1/5), 0 (1/5), or uniform 0...30 (3/5).
    private func nullableScore(_ rng: Prng) -> Int? { return { () in switch rng.intIn(0, 4) {
        case 0:
            return nil
        case 1:
            return 0
        default:
            return rng.intIn(0, 30)
    } }() }

    private func ref(_ h: Int?, _ a: Int?, _ ph: Int?, _ pa: Int?) -> String? { return { () in if (h != nil && a != nil && ph != nil && pa != nil) {
        return "\(ks(h))-\(ks(a)) (\(ks(ph))-\(ks(pa)) pen)"
    } else if (h != nil && a != nil) {
        return "\(ks(h))-\(ks(a))"
    } else if (ph != nil && pa != nil) {
        return "Pens \(ks(ph))-\(ks(pa))"
    } else {
        return nil
    } }() }

    private func check(_ h: Int?, _ a: Int?, _ ph: Int?, _ pa: Int?) -> String? {
        var got = Format.scoreLine(h, a, ph, pa)
        var want = ref(h, a, ph, pa)
        if got != want { return "scoreLine(\(ks(h)), \(ks(a)), \(ks(ph)), \(ks(pa))) \(ks(got)) != \(ks(want))" }
        if got != nil && got!.any { $0.code > 127 } { return "scoreLine(\(ks(h)), \(ks(a)), \(ks(ph)), \(ks(pa))) non-ASCII: \(ks(got))" }
        return nil
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var h = nullableScore(rng)
        var a = nullableScore(rng)
        var ph = nullableScore(rng)
        var pa = nullableScore(rng)
        check(h, a, ph, pa).let_ { fail("Property 15 failed: seed=\(ks(seed)) step=0 op=scoreLine: \(ks($0))") }
    }

        func testScoreLineRandom() {
        for itv in 0..<ITERATIONS { runSeed(SEED + itv) }
    }

        func testScoreLineEdges() {
        var cases = [
            [0, 0, nil, nil, "0-0"],
            [0, 0, 0, 0, "0-0 (0-0 pen)"],
            [nil, nil, 0, 0, "Pens 0-0"],
            [30, 30, 30, 30, "30-30 (30-30 pen)"],
            [2, 2, 4, 3, "2-2 (4-3 pen)"],
            [2, 2, 4, nil, "2-2"],
            [2, 2, nil, 3, "2-2"],
            [2, nil, 4, 3, "Pens 4-3"],
            [nil, 2, 4, 3, "Pens 4-3"],
            [2, nil, 4, nil, nil],
            [nil, nil, nil, nil, nil],
        ]
        cases.forEachIndexed { i, c in
            var h = c[0] as! Int?
            var a = c[1] as! Int?
            var ph = c[2] as! Int?
            var pa = c[3] as! Int?
            var got = Format.scoreLine(h, a, ph, pa)
            if got != (c[4] as? String) { fail("Property 15 failed: case \(ks(i)): \(ks(got)) != \(ks(c[4]))") }
            check(h, a, ph, pa).let_ { fail("Property 15 failed: case \(ks(i)): \(ks($0))") }
        }
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 100
private let SEED = 15000

