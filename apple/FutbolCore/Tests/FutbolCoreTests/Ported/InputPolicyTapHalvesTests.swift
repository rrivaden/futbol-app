// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/InputPolicyTapHalvesTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Action = InputPolicy.Action


// Port of garmin/test/InputPolicyTapHalvesTest.mc: tap-half boundaries (Req 2.5, 12.7).
// Paused quadrants (integer w/2, h/2): y >= h/2 -> END_HALF; else x < w/2 -> RESUME; else STOP.
// Playing page 0: score on -> x < w/2 GOAL_HOME else GOAL_AWAY; score off -> NONE.
// Controller-level examples feed the InputPolicy action into a MatchController.
final class InputPolicyTapHalvesTests: XCTestCase {
    private lazy var paused = { [self] (x: Int, y: Int, w: Int, h: Int) in InputPolicy.onTap(MatchState.Id.paused, false, 0, x, y, w, h, false) }

    private lazy var playing = { [self] (x: Int, y: Int, w: Int, h: Int, scoreOn: Bool) in InputPolicy.onTap(MatchState.Id.playing, false, 0, x, y, w, h, scoreOn) }

    private func pausedRef(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Action { return if y >= h / 2 { Action.endHalf } else if x < w / 2 { Action.resume } else { Action.stop } }

    private func checkPausedSize(_ w: Int, _ h: Int) {
        var xs = [0, w / 2 - 1, w / 2, w / 2 + 1, w - 1]
        var ys = [0, h / 2 - 1, h / 2, h / 2 + 1, h - 1]
        for x in xs { for y in ys { assertEquals(pausedRef(x, y, w, h), paused(x, y, w, h), "\(ks(w))x\(ks(h)) (\(ks(x)),\(ks(y)))") }}
        assertEquals(Action.resume, pausedRef(w / 2 - 1, h / 2 - 1, w, h))
        assertEquals(Action.stop, pausedRef(w / 2, h / 2 - 1, w, h))
        assertEquals(Action.endHalf, pausedRef(0, h / 2, w, h))
    }

    private func checkScoreSize(_ w: Int, _ h: Int) {
        var mid = w / 2
        var y = h / 2
        var xs = [mid - 1, mid, mid + 1]
        var on = [Action.goalHome, Action.goalAway, Action.goalAway]
        for i in xs.indices {
            assertEquals(Action.none, playing(xs[i], y, w, h, false), "\(ks(w))x\(ks(h)) score off x=\(ks(xs[i]))")
            assertEquals(on[i], playing(xs[i], y, w, h, true), "\(ks(w))x\(ks(h)) score on x=\(ks(xs[i]))")
        }
    }

    /** Applies an action to the controller the way the in-match delegate does. */
    private func dispatch(_ r: ControllerRig, _ a: Action) {
        switch a {
            case Action.resume:
                r.ctl.onResumeTapped()
            case Action.stop:
                r.ctl.onStopTapped()
            case Action.goalHome:
                r.ctl.onGoal(true)
            case Action.goalAway:
                r.ctl.onGoal(false)
            default:
                break
        }
    }

        func testPausedHalves() {
        checkPausedSize(240, 240)
        checkPausedSize(218, 218)
        checkPausedSize(241, 241)
        checkPausedSize(240, 241)
        checkPausedSize(176, 280)
        checkPausedSize(280, 176)
    }

        func testScoreHalves() {
        checkScoreSize(240, 240)
        checkScoreSize(241, 241)
        checkScoreSize(176, 280)
        checkScoreSize(281, 176)
    }

        func testControllerPausedTaps() {
        var w = 240
        var h = 240
        var r = ControllerRig(scoreOn: false)
        r.ctl.onButton() // Playing
        r.ctl.onButton() // Paused
        for x in [0, w / 2 - 1, w / 2, w - 1] {
            var a = paused(x, h / 2, w, h)
            assertEquals(Action.endHalf, a, "bottom tap x=\(ks(x))")
            dispatch(r, a) // not confirmed: nothing happens
        }
        assertEquals(MatchState.Id.paused, r.ctl.getState(), "unconfirmed End half")
        dispatch(r, paused(w / 2 - 1, h / 2 - 1, w, h))
        assertEquals(MatchState.Id.playing, r.ctl.getState(), "top-left tap")
        r.ctl.onButton()
        dispatch(r, paused(w / 2, h / 2 - 1, w, h))
        assertEquals(MatchState.Id.summary, r.ctl.getState(), "top-right tap")
        assertEquals(MatchState.EndReason.stopped, r.ctl.endReason())

        var e = ControllerRig(scoreOn: false)
        e.ctl.onButton()
        e.ctl.onButton()
        if paused(w / 2, h / 2, w, h) == Action.endHalf { e.ctl.onEndHalfConfirmed() }
        assertEquals(MatchState.Id.halftime, e.ctl.getState(), "confirmed End half")
    }

        func testControllerScoreTaps() {
        var w = 240
        var h = 240
        var off = ControllerRig(scoreOn: false)
        off.ctl.onButton()
        var m = off.mark()
        dispatch(off, playing(w / 2 - 1, 120, w, h, off.ctl.scoreEnabled()))
        dispatch(off, playing(w / 2, 120, w, h, off.ctl.scoreEnabled()))
        off.ctl.onGoal(true) // even a goal reaching the controller with score off is a no-op
        assertTrue(off.unchangedSince(m), "score off: recorder calls/facts/goal ticks changed")
        assertNull(off.ctl.homeScore())
        assertNull(off.ctl.awayScore())
        assertEquals(MatchState.Id.playing, off.ctl.getState())

        var on = ControllerRig(scoreOn: true)
        on.ctl.onButton()
        dispatch(on, playing(w / 2 - 1, 120, w, h, on.ctl.scoreEnabled()))
        dispatch(on, playing(w / 2, 120, w, h, on.ctl.scoreEnabled()))
        dispatch(on, playing(w / 2 + 1, 120, w, h, on.ctl.scoreEnabled()))
        assertEquals(1, on.ctl.homeScore())
        assertEquals(2, on.ctl.awayScore())
    }
}
