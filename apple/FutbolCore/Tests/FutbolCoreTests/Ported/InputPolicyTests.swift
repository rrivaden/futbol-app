// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/InputPolicyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Action = InputPolicy.Action
private typealias Id = MatchState.Id


// Port of garmin/test/InputPolicyTest.mc: InputPolicy examples and Property 6
// (in-match-focus-loss-hardening, core part). The two Garmin watchdog splits of Property 6
// (PropertyA/B, seeds 0...49 and 50...99) are one Kotlin test.
final class InputPolicyTests: XCTestCase {


    private lazy var tap = { [self] (s: Id, locked: Bool, page: Int, x: Int, y: Int, scoreOn: Bool) in InputPolicy.onTap(s, locked, page, x, y, W, H, scoreOn) }

        func testPausedTapHalves() {
        assertEquals(Action.resume, tap(Id.paused, false, 0, 60, 30, false), "paused top-left")
        assertEquals(Action.stop, tap(Id.paused, false, 0, 180, 30, false), "paused top-right")
        assertEquals(Action.stop, tap(Id.paused, false, 0, 120, 30, false), "paused top, x: w/2")
        assertEquals(Action.endHalf, tap(Id.paused, false, 0, 120, 200, false), "paused bottom")
        assertEquals(Action.resume, tap(Id.paused, false, 0, 10, 30, true), "paused top, score on, left")
        assertEquals(Action.endHalf, tap(Id.paused, false, 0, 230, 200, true), "paused bottom, score on, right")
        assertEquals(Action.endHalf, tap(Id.paused, false, 0, 10, 200, true), "paused bottom, score on, left")
    }

        func testScoreTaps() {
        assertEquals(Action.goalHome, tap(Id.playing, false, 0, 20, 120, true), "playing p0 left")
        assertEquals(Action.goalAway, tap(Id.playing, false, 0, 220, 120, true), "playing p0 right")
        assertEquals(Action.none, tap(Id.playing, false, 1, 20, 120, true), "playing p1 left")
        assertEquals(Action.none, tap(Id.playing, false, 0, 20, 120, false), "playing p0 score off")
        assertEquals(Action.none, tap(Id.halftime, false, 0, 20, 120, true), "halftime")
        assertEquals(Action.none, tap(Id.summary, false, 0, 20, 120, true), "summary")
        assertEquals(Action.none, tap(Id.saveMenu, false, 0, 20, 120, true), "save menu")
    }

        func testPreMatchTapDismissesReminder() {
        assertEquals(Action.dismissReminder, tap(Id.preMatch, false, 0, 120, 120, false))
    }

        func testLockedTapsAreNone() {
        assertEquals(Action.none, tap(Id.paused, true, 0, 120, 30, true), "locked paused top")
        assertEquals(Action.none, tap(Id.paused, true, 0, 120, 200, true), "locked paused bottom")
        assertEquals(Action.none, tap(Id.playing, true, 0, 20, 120, true), "locked playing left")
        assertEquals(Action.none, tap(Id.playing, true, 0, 220, 120, true), "locked playing right")
        assertEquals(Action.none, tap(Id.halftime, true, 0, 120, 120, true), "locked halftime")
    }

        func testSwipePages() {
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.swipeUp, 0, 2), "up 0/2")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.swipeUp, 1, 2), "up 1/2 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.swipeDown, 0, 2), "down 0/2 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.swipeDown, 2, 5), "down 2/5")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.swipeUp, 4, 5), "up 4/5 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.swipeRight, 1, 2), "right")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.swipeLeft, 0, 2), "left")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.swipeUp, 0, 1), "single page")
        assertEquals(0, InputPolicy.onSwipe(true, InputPolicy.swipeUp, 0, 2), "locked up")
        assertEquals(1, InputPolicy.onSwipe(true, InputPolicy.swipeDown, 1, 2), "locked down")
    }

        func testBackConsumption() {
        assertEquals(true, InputPolicy.onBack(false, Id.playing), "playing")
        assertEquals(true, InputPolicy.onBack(false, Id.paused), "paused")
        assertEquals(true, InputPolicy.onBack(false, Id.halftime), "halftime")
        assertEquals(false, InputPolicy.onBack(false, Id.preMatch), "pre-match")
        assertEquals(false, InputPolicy.onBack(false, Id.summary), "summary")
        assertEquals(false, InputPolicy.onBack(false, Id.saveMenu), "save menu")
        assertEquals(true, InputPolicy.onBack(true, Id.playing), "locked playing")
        assertEquals(true, InputPolicy.onBack(true, Id.paused), "locked paused")
        assertEquals(true, InputPolicy.onBack(true, Id.halftime), "locked halftime")
    }

        func testConsumesUnmapped() {
        assertEquals(false, InputPolicy.consumesUnmapped(Id.preMatch))
        for s in [Id.playing, Id.paused, Id.halftime, Id.fullTime, Id.shootout, Id.summary, Id.saveMenu] {
            assertEquals(true, InputPolicy.consumesUnmapped(s), s.garminName)
        }
    }

    // One random trace over every intent with the lock set at random after every step. After
    // every step consumesUnmapped(state) is true exactly in the Match states, whatever the lock.
    private func p6Trace(_ seed: Int) {
        var rng = Prng(seed)
        var r = ControllerRig()
        var c = r.ctl
        c.applyKnockout(rng.bool())
        c.applyHalfLength(rng.intIn(1, 5))
        for step in 1...P6_STEPS {
            var a = rng.intIn(0, 19)
            switch a {
                case 0:
                    c.onResumeTapped()
                case 1:
                    c.onStopTapped()
                case 2:
                    c.onEndHalfConfirmed()
                case 3:
                    c.onGoal(rng.bool())
                case 4:
                    c.onKick(rng.bool(), rng.bool())
                case 5:
                    c.onExtraTimeChosen()
                case 6:
                    c.onPenaltiesChosen()
                case 7:
                    c.onEndMatchConfirmed()
                case 8:
                    c.onEndShootoutConfirmed()
                case 9:
                    c.onSummaryDone()
                case 10:
                    c.onResumeChosen()
                case 11:
                    c.onSaveChosen()
                case 12:
                    c.onDiscardConfirmed()
                case 13:
                    c.onFullTimeEndMatch()
                case 14, 15:
                    r.time.advance(Int64(1000) * rng.intIn(1, 400))
                    c.tick()
                default:
                    c.onButton()
            }
            c.setLocked(rng.bool())
            var s = c.getState()
            assertEquals(
                s != Id.preMatch,
                InputPolicy.consumesUnmapped(s),
                "Property 6 seed \(ks(seed)) step \(ks(step)) action \(ks(a)) state \(ks(s)) locked \(ks(c.isLocked()))",
            )
        }
    }

    // Feature: in-match-focus-loss-hardening, Property 6: In-match input never falls through
        func testConsumesUnmappedProperty() {
        for s in Id.values() {
            for l in 0...1 {
                assertEquals(s != Id.preMatch, InputPolicy.consumesUnmapped(s), "state \(ks(s)) locked \(ks(l == 1))")
            }
        }
        for i in 0..<P6_TRACES { p6Trace(P6_SEED_BASE + i) }
    }
}

// Hoisted from the Kotlin companion object.

private let W = 240
private let H = 240
private let P6_SEED_BASE = 70000
private let P6_STEPS = 40
private let P6_TRACES = 100

