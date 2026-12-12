// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/PeriodsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias BreakKind = Periods.BreakKind
private typealias EndKind = Periods.EndKind
private typealias Kind = Periods.Kind


// Port of garmin/test/PeriodsPropertyTest.mc.
//
// Feature: extra-time-and-penalties, Property 2: One Period-naming rule
// For any n in 1...4 and Period p in 1...n+2: Periods.kind is ET_1 for p == n + 1, ET_2 for
// p == n + 2, and for p <= n the kind Renderer.periodName picked (HALF_1 / HALF_2 when n <= 2,
// else PERIOD_N); Periods.label is "ET1" / "ET2" for ET Halves and equals Format.periodLabel
// for p <= n. endKind and breakKind match their tables, with no Knockout input. lengthMin
// returns the ET Length exactly when p > n.
// Validates: Requirements 2.1, 2.4, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3
//
// The (n, p) space has 18 points, so $0 is checked exhaustively. lengthMin is also checked
// over seeded random minutes; each iteration builds its own Prng from (base seed + iteration).
final class PeriodsPropertyTests: XCTestCase {


    private func refLabel(_ p: Int, _ n: Int) -> String { return ((n <= 2) ? "\(ks(p))H" : "P\(ks(p))") }

    private func refKind(_ p: Int, _ n: Int) -> Kind { return { () in if (n <= 2 && p == 1) {
        return Kind.half1
    } else if (n <= 2 && p == 2) {
        return Kind.half2
    } else {
        return Kind.periodN
    } }() }

    private func refEnd(_ p: Int, _ n: Int) -> EndKind { return { () in if (p < n) {
        return EndKind.endHalfTime
    } else if (p == n) {
        return EndKind.endFullTime
    } else if (p == n + 1) {
        return EndKind.endEtHalfTime
    } else {
        return EndKind.endOfEt
    } }() }

    // Defined for p in 1...n+1: a break follows those Periods.
    private func refBreak(_ p: Int, _ n: Int) -> BreakKind { return { () in if (p < n) {
        return BreakKind.breakHalfTime
    } else if (p == n) {
        return BreakKind.breakEt
    } else {
        return BreakKind.breakEtHalfTime
    } }() }

    private func checkNaming(_ p: Int, _ n: Int) -> String? {
        var where_ = "n \(ks(n)) p \(ks(p)): "
        var k = ((p <= n) ? refKind(p, n) : (p == n + 1 ? Kind.et1 : Kind.et2))
        if Periods.kind(p, n) != k { return where_ + "kind \(ks(Periods.kind(p, n))) != \(ks(k))" }
        var l = ((p <= n) ? refLabel(p, n) : (p == n + 1 ? "ET1" : "ET2"))
        if Periods.label(p, n) != l { return where_ + "label \(ks(Periods.label(p, n))) != \(ks(l))" }
        if Periods.endKind(p, n) != refEnd(p, n) { return where_ + "endKind \(ks(Periods.endKind(p, n))) != \(ks(refEnd(p, n)))" }
        if (p <= n + 1 && Periods.breakKind(p, n) != refBreak(p, n)) {
            return where_ + "breakKind \(ks(Periods.breakKind(p, n))) != \(ks(refBreak(p, n)))"
        }
        return nil
    }

    private func checkLength(_ p: Int, _ n: Int, _ halfMin: Int, _ etMin: Int) -> String? {
        var want = ((p > n) ? etMin : halfMin)
        var got = Periods.lengthMin(p, n, halfMin, etMin)
        return ((got != want) ? "n \(ks(n)) p \(ks(p)) half \(ks(halfMin)) et \(ks(etMin)): lengthMin \(ks(got)) != \(ks(want))" : nil)
    }

        func testPeriodsNamingExhaustive() {
        for n in 1...4 {
            for p in 1...n + 2 {
                var err = checkNaming(p, n) ?? checkLength(p, n, 45, 15)
                if err != nil { fail("Property 2 failed: seed=-1 step=\(ks(p)) op=naming \(ks(err))") }
            }
        }
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var n = rng.intIn(1, 4)
        var halfMin = rng.intIn(1, 60)
        var etMin = rng.intIn(5, 30)
        for p in 1...n + 2 {
            checkLength(p, n, halfMin, etMin).let_ { fail("Property 2 failed: seed=\(ks(seed)) step=\(ks(p)) op=lengthMin \(ks($0))") }
        }
    }

        func testPeriodsLengthRandom() {
        for itv in 0..<ITERATIONS { runSeed(SEED + itv) }
    }

        func testPeriodsLabelExamples() {
        assertEquals("1H", Periods.label(1, 2))
        assertEquals("2H", Periods.label(2, 2))
        assertEquals("P3", Periods.label(3, 3))
        assertEquals("ET1", Periods.label(3, 2))
        assertEquals("ET2", Periods.label(4, 2))
    }

    // Enum order is the Garmin declaration order (ordinal-based ports rely on $0).
        func testEnumOrderMatchesGarmin() {
        assertEquals(["HALF_1", "HALF_2", "PERIOD_N", "ET_1", "ET_2"], Kind.allCases.map { $0.garminName })
        assertEquals(["BREAK_HALF_TIME", "BREAK_ET", "BREAK_ET_HALF_TIME", "BREAK_FULL_TIME"], BreakKind.allCases.map { $0.garminName })
        assertEquals(["END_HALF_TIME", "END_FULL_TIME", "END_ET_HALF_TIME", "END_OF_ET"], EndKind.allCases.map { $0.garminName })
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 100
private let SEED = 2000

