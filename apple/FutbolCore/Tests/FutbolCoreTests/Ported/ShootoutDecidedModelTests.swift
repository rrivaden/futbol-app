// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/ShootoutDecidedModelTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Winner = Shootout.Winner


// Port of garmin/test/ShootoutDecidedModelTest.mc (exhaustive halves and random splits merged).
//
// Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
// For any Kick counts and results with kh, ka in 0...30, isDecided() equals a reference that,
// when kh <= 5 and ka <= 5, enumerates every outcome of each team's remaining Kicks up to 5 and
// returns true exactly when the same team wins strictly in all of them; otherwise $0 returns
// true exactly when kh == ka and the scores differ. winner() is the leading team when decided
// and NONE otherwise.
// Validates: Requirements 6.8
//
// The reference enumerates extra goals per team (0...remaining) rather than the 2^r sequences:
// the order of the remaining Kicks does not change the final score.
final class ShootoutDecidedModelTests: XCTestCase {


    private func refWinner(_ kh: Int, _ ka: Int, _ sh: Int, _ sa: Int) -> Winner {
        if (kh <= 5 && ka <= 5) {
            var homeAll = true
            var awayAll = true
            for eh in 0...5 - kh {
                for ea in 0...5 - ka {
                    var h = sh + eh
                    var a = sa + ea
                    if !(h > a) { homeAll = false }
                    if !(a > h) { awayAll = false }
                }
            }
            return ((homeAll) ? Winner.home : ((awayAll) ? Winner.away : Winner.none))
        }
        if kh == ka && sh != sa { return ((sh > sa) ? Winner.home : Winner.away) }
        return Winner.none
    }

    private func check(_ s: Shootout, _ kh: Int, _ ka: Int, _ sh: Int, _ sa: Int) -> String? {
        if (s.kicks(true) != kh || s.kicks(false) != ka || s.score(true) != sh || s.score(false) != sa) {
            return "counters \(ks(s.kicks(true)))/\(ks(s.kicks(false))) \(ks(s.score(true)))-\(ks(s.score(false))) != \(ks(kh))/\(ks(ka)) \(ks(sh))-\(ks(sa))"
        }
        var w = refWinner(kh, ka, sh, sa)
        var decided = w != Winner.none
        if s.isDecided() != decided { return "kh \(ks(kh)) ka \(ks(ka)) \(ks(sh))-\(ks(sa)): isDecided \(ks(s.isDecided())) != \(ks(decided))" }
        if s.winner() != w { return "kh \(ks(kh)) ka \(ks(ka)) \(ks(sh))-\(ks(sa)): winner \(ks(s.winner())) != \(ks(w))" }
        return nil
    }

    private func build(_ kh: Int, _ ka: Int, _ sh: Int, _ sa: Int) -> Shootout {
        var s = Shootout()
        for i in 0..<kh { s.add(true, i < sh) }
        for i in 0..<ka { s.add(false, i < sa) }
        return s
    }

        func testShootoutDecidedExhaustive() {
        for kh in 0...5 { for ka in 0...5 { for sh in 0...kh { for sa in 0...ka {
            check(build(kh, ka, sh, sa), kh, ka, sh, sa).let_ { fail("Property 7 failed: seed=-1 step=0 op=exhaustive \(ks($0))") }
        } }}}
    }

    // Teams mostly alternate so sudden death with equal counts is common; up to 62 Kicks reach
    // the 30-Kick cap. Checked after every add.
    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var s = Shootout()
        var kh = 0
        var ka = 0
        var sh = 0
        var sa = 0
        var pScore = rng.intIn(20, 90)
        var home = rng.bool()
        var n = rng.intIn(0, MAX_SEQ)
        for step in 0..<n {
            if rng.intIn(0, 99) < 20 { home = rng.bool() }
            var scored = rng.intIn(0, 99) < pScore
            var ok = s.add(home, scored)
            var cap = ((home) ? kh >= Shootout.maxKicks : ka >= Shootout.maxKicks)
            if ok == cap { fail("Property 7 failed: seed=\(ks(seed)) step=\(ks(step)) op=add(\(ks(home)),\(ks(scored))) returned \(ks(ok)) at cap \(ks(cap))") }
            if (ok) {
                if (home) {
                    kh += 1
                    sh += ((scored) ? 1 : 0)
                } else {
                    ka += 1
                    sa += ((scored) ? 1 : 0)
                }
            }
            check(s, kh, ka, sh, sa).let_ { fail("Property 7 failed: seed=\(ks(seed)) step=\(ks(step)) op=add(\(ks(home)),\(ks(scored))): \(ks($0))") }
            home = !home
        }
    }

        func testShootoutDecidedRandom() {
        for itv in 0..<ITERATIONS { runSeed(SEED + itv) }
    }

    // 3-0 after 3 each decided; 4-3 after 5 each decided; 5-5 then 6-5 after 6 each decided;
    // 6-5 with 6 home and 5 away Kicks not decided.
        func testShootoutDecidedExamples() {
        var s = build(3, 3, 3, 0)
        assertTrue(s.isDecided())
        assertEquals(Winner.home, s.winner())
        s = build(5, 5, 4, 3)
        assertTrue(s.isDecided())
        assertEquals(Winner.home, s.winner())
        s = build(5, 5, 5, 5)
        assertFalse(s.isDecided())
        assertEquals(Winner.none, s.winner())
        s.add(true, true)
        assertFalse(s.isDecided())
        s.add(false, false)
        assertTrue(s.isDecided())
        assertEquals(Winner.home, s.winner())
    }

        func testWinnerEnumOrderMatchesGarmin() {
        assertEquals(["NONE", "HOME", "AWAY"], Winner.allCases.map { $0.garminName })
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 100
private let MAX_SEQ = 62
private let SEED = 7000

