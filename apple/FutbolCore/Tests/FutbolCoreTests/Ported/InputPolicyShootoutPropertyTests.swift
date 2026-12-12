// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/InputPolicyShootoutPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Action = InputPolicy.Action
private typealias Id = MatchState.Id


// Port of garmin/test/InputPolicyShootoutPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
//
// For any screen size w, h in [100, 500] and tap (x, y) inside $0, onTap(SHOOTOUT, false, ...)
// returns the Kick action for team x < w/2 ? home : away and result y < h/2 ? scored : missed.
// In every state, including FULL_TIME and SHOOTOUT, a locked tap returns NONE and a locked swipe
// keeps the page. onBack is PLAYING.contains(true), PAUSED, HALFTIME, FULL_TIME and SHOOTOUT, locked or
// not. other.contains(Taps) states map as before self feature.
// **Validates: Requirements 5.2, 5.10, 6.9, 11.6, 11.7 (extra-time-and-penalties)**
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays
// with Prng(seed).
final class InputPolicyShootoutPropertyTests: XCTestCase {


    // Value in [lo, hi], biased towards both ends.
    private func coord(_ rng: Prng, _ lo: Int, _ hi: Int) -> Int { return { () in switch rng.intIn(0, 3) {
            case 0:
                return lo
            case 1:
                return hi
            default:
                return rng.intIn(lo, hi)
        } }() }

    private func refShootout(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Action { return if (x < w / 2) {
            if y < h / 2 { Action.kickHomeScored } else { Action.kickHomeMissed }
        } else {
            if y < h / 2 { Action.kickAwayScored } else { Action.kickAwayMissed }
        } }

    // Reference model of unlocked taps outside SHOOTOUT, as before self feature.
    private func refOther(_ state: Id, _ page: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ scoreOn: Bool) -> Action { return { () in switch state {
            case Id.paused:
                return ((y >= h / 2) ? Action.endHalf : ((x < w / 2) ? Action.resume : Action.stop))
            case Id.playing:
                return ((scoreOn && page == 0) ? (((x < w / 2) ? Action.goalHome : Action.goalAway)) : Action.none)
            case Id.preMatch:
                return Action.dismissReminder
            default:
                return Action.none
        } }() }

    private lazy var desc = { [self] (state: Id, locked: Bool, page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Bool) in "onTap(\(ks(state)), \(ks(locked)), \(ks(page)), \(ks(x)), \(ks(y)), \(ks(w)), \(ks(h)), \(ks(scoreOn)))" }

    // Boundaries at x = w/2 - 1, w/2 and y = h/2 - 1, h/2 on one screen.
    private func checkBoundaries(_ w: Int, _ h: Int) {
        var mx = w / 2
        var my = h / 2
        var cases =
            [
                (mx - 1, my - 1, Action.kickHomeScored),
                (mx, my - 1, Action.kickAwayScored),
                (mx - 1, my, Action.kickHomeMissed),
                (mx, my, Action.kickAwayMissed),
                (0, 0, Action.kickHomeScored),
                (w - 1, 0, Action.kickAwayScored),
                (0, h - 1, Action.kickHomeMissed),
                (w - 1, h - 1, Action.kickAwayMissed),
            ]
        for (x, y, e) in cases {
            assertEquals(e, InputPolicy.onTap(Id.shootout, false, 0, x, y, w, h, true), "Property 14: \(ks(desc(Id.shootout, false, 0, x, y, w, h, true)))")
            assertEquals(Action.none, InputPolicy.onTap(Id.shootout, true, 0, x, y, w, h, true), "Property 14: \(ks(desc(Id.shootout, true, 0, x, y, w, h, true)))")
        }
    }

    // Boundary examples on 240x240 and 218x218.
        func testShootoutQuadrantBoundaries() {
        checkBoundaries(240, 240)
        checkBoundaries(218, 218)
    }

    // Random unlocked Shootout taps give the quadrant's Kick action.
        func testShootoutQuadrantsProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_QUAD + itv
            var rng = Prng(seed)
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, 0, h - 1)
            var a = InputPolicy.onTap(Id.shootout, false, page, x, y, w, h, scoreOn)
            var e = refShootout(x, y, w, h)
            if a != e { fail("Property 14 failed: seed=\(ks(seed)) step=0 op=\(ks(desc(Id.shootout, false, page, x, y, w, h, scoreOn))) returned \(ks(a)), expected \(ks(e))") }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }

    // Locked taps are NONE and locked swipes keep the every.contains(page) state; onBack is the.contains(true)
    // five in-match states, locked or not.
        func testShootoutLockAndBackProperty() {
        var seenFullTime = false
        var seenShootout = false
        for itv in 0..<ITERATIONS {
            var seed = SEED_LOCKED + itv
            var rng = Prng(seed)
            var st = ALL_STATES[rng.intIn(0, ALL_STATES.count - 1)]
            if st == Id.fullTime { seenFullTime = true }
            if st == Id.shootout { seenShootout = true }
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, 0, h - 1)
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if a != Action.none { fail("Property 14 failed: seed=\(ks(seed)) step=0 op=\(ks(desc(st, true, page, x, y, w, h, scoreOn))) returned \(ks(a)), expected NONE") }
            var dir = rng.intIn(0, 3)
            var count = rng.intIn(1, 4)
            var p = rng.intIn(0, count - 1)
            var np = InputPolicy.onSwipe(true, dir, p, count)
            if np != p { fail("Property 14 failed: seed=\(ks(seed)) step=1 op=onSwipe(true, \(ks(dir)), \(ks(p)), \(ks(count))) returned \(ks(np))") }
            var bs = BACK_CONSUMED[rng.intIn(0, BACK_CONSUMED.count - 1)]
            var locked = rng.bool()
            if !InputPolicy.onBack(locked, bs) { fail("Property 14 failed: seed=\(ks(seed)) step=2 op=onBack(\(ks(locked)), \(ks(bs))) returned false") }
        }
        for s in BACK_CONSUMED {
            assertTrue(InputPolicy.onBack(false, s) && InputPolicy.onBack(true, s), "Property 14: onBack not state.contains(consumed) \(ks(s))")
        }
        assertTrue(seenFullTime && seenShootout, "Property 14: vacuous lock run (FULL_TIME \(ks(seenFullTime)), SHOOTOUT \(ks(seenShootout)))")
    }

    // Unlocked taps outside SHOOTOUT match the pre-feature reference model.
        func testNonShootoutTapsUnchangedProperty() {
        var runs = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED_OTHER + itv
            var rng = Prng(seed)
            var st = NON_SHOOTOUT[rng.intIn(0, NON_SHOOTOUT.count - 1)]
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, 0, h - 1)
            var a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn)
            var e = refOther(st, page, x, y, w, h, scoreOn)
            if a != e { fail("Property 14 failed: seed=\(ks(seed)) step=0 op=\(ks(desc(st, false, page, x, y, w, h, scoreOn))) returned \(ks(a)), reference \(ks(e))") }
            runs += 1
        }
        assertEquals(ITERATIONS, runs)
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 200
private let SEED_QUAD = 41000
private let SEED_LOCKED = 42000
private let SEED_OTHER = 43000
private let ALL_STATES = Id.values().toList()
private let NON_SHOOTOUT = [Id.preMatch, Id.playing, Id.paused, Id.halftime, Id.summary, Id.saveMenu, Id.fullTime]
private let BACK_CONSUMED = [Id.playing, Id.paused, Id.halftime, Id.fullTime, Id.shootout]

