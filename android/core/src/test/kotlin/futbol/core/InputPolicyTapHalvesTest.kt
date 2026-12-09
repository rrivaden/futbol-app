package futbol.core

import futbol.core.InputPolicy.Action
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/InputPolicyTapHalvesTest.mc: tap-half boundaries (Req 2.5, 12.7).
// Paused quadrants (integer w/2, h/2): y >= h/2 -> END_HALF; else x < w/2 -> RESUME; else STOP.
// Playing page 0: score on -> x < w/2 GOAL_HOME else GOAL_AWAY; score off -> NONE.
// Controller-level examples feed the InputPolicy action into a MatchController.
class InputPolicyTapHalvesTest {
    private fun paused(x: Int, y: Int, w: Int, h: Int) = InputPolicy.onTap(MatchState.Id.PAUSED, false, 0, x, y, w, h, false)

    private fun playing(x: Int, y: Int, w: Int, h: Int, scoreOn: Boolean) =
        InputPolicy.onTap(MatchState.Id.PLAYING, false, 0, x, y, w, h, scoreOn)

    private fun pausedRef(x: Int, y: Int, w: Int, h: Int): Action =
        if (y >= h / 2) Action.END_HALF else if (x < w / 2) Action.RESUME else Action.STOP

    private fun checkPausedSize(w: Int, h: Int) {
        val xs = listOf(0, w / 2 - 1, w / 2, w / 2 + 1, w - 1)
        val ys = listOf(0, h / 2 - 1, h / 2, h / 2 + 1, h - 1)
        for (x in xs) for (y in ys) assertEquals(pausedRef(x, y, w, h), paused(x, y, w, h), "${w}x$h ($x,$y)")
        assertEquals(Action.RESUME, pausedRef(w / 2 - 1, h / 2 - 1, w, h))
        assertEquals(Action.STOP, pausedRef(w / 2, h / 2 - 1, w, h))
        assertEquals(Action.END_HALF, pausedRef(0, h / 2, w, h))
    }

    private fun checkScoreSize(w: Int, h: Int) {
        val mid = w / 2
        val y = h / 2
        val xs = listOf(mid - 1, mid, mid + 1)
        val on = listOf(Action.GOAL_HOME, Action.GOAL_AWAY, Action.GOAL_AWAY)
        for (i in xs.indices) {
            assertEquals(Action.NONE, playing(xs[i], y, w, h, false), "${w}x$h score off x=${xs[i]}")
            assertEquals(on[i], playing(xs[i], y, w, h, true), "${w}x$h score on x=${xs[i]}")
        }
    }

    /** Applies an action to the controller the way the in-match delegate does. */
    private fun dispatch(r: ControllerRig, a: Action) {
        when (a) {
            Action.RESUME -> r.ctl.onResumeTapped()
            Action.STOP -> r.ctl.onStopTapped()
            Action.GOAL_HOME -> r.ctl.onGoal(true)
            Action.GOAL_AWAY -> r.ctl.onGoal(false)
            else -> {}
        }
    }

    @Test
    fun pausedHalves() {
        checkPausedSize(240, 240)
        checkPausedSize(218, 218)
        checkPausedSize(241, 241)
        checkPausedSize(240, 241)
        checkPausedSize(176, 280)
        checkPausedSize(280, 176)
    }

    @Test
    fun scoreHalves() {
        checkScoreSize(240, 240)
        checkScoreSize(241, 241)
        checkScoreSize(176, 280)
        checkScoreSize(281, 176)
    }

    @Test
    fun controllerPausedTaps() {
        val w = 240
        val h = 240
        val r = ControllerRig(scoreOn = false)
        r.ctl.onButton() // Playing
        r.ctl.onButton() // Paused
        for (x in listOf(0, w / 2 - 1, w / 2, w - 1)) {
            val a = paused(x, h / 2, w, h)
            assertEquals(Action.END_HALF, a, "bottom tap x=$x")
            dispatch(r, a) // not confirmed: nothing happens
        }
        assertEquals(MatchState.Id.PAUSED, r.ctl.getState(), "unconfirmed End half")
        dispatch(r, paused(w / 2 - 1, h / 2 - 1, w, h))
        assertEquals(MatchState.Id.PLAYING, r.ctl.getState(), "top-left tap")
        r.ctl.onButton()
        dispatch(r, paused(w / 2, h / 2 - 1, w, h))
        assertEquals(MatchState.Id.SUMMARY, r.ctl.getState(), "top-right tap")
        assertEquals(MatchState.EndReason.STOPPED, r.ctl.endReason())

        val e = ControllerRig(scoreOn = false)
        e.ctl.onButton()
        e.ctl.onButton()
        if (paused(w / 2, h / 2, w, h) == Action.END_HALF) e.ctl.onEndHalfConfirmed()
        assertEquals(MatchState.Id.HALFTIME, e.ctl.getState(), "confirmed End half")
    }

    @Test
    fun controllerScoreTaps() {
        val w = 240
        val h = 240
        val off = ControllerRig(scoreOn = false)
        off.ctl.onButton()
        val m = off.mark()
        dispatch(off, playing(w / 2 - 1, 120, w, h, off.ctl.scoreEnabled()))
        dispatch(off, playing(w / 2, 120, w, h, off.ctl.scoreEnabled()))
        off.ctl.onGoal(true) // even a goal reaching the controller with score off is a no-op
        assertTrue(off.unchangedSince(m), "score off: recorder calls/facts/goal ticks changed")
        assertNull(off.ctl.homeScore())
        assertNull(off.ctl.awayScore())
        assertEquals(MatchState.Id.PLAYING, off.ctl.getState())

        val on = ControllerRig(scoreOn = true)
        on.ctl.onButton()
        dispatch(on, playing(w / 2 - 1, 120, w, h, on.ctl.scoreEnabled()))
        dispatch(on, playing(w / 2, 120, w, h, on.ctl.scoreEnabled()))
        dispatch(on, playing(w / 2 + 1, 120, w, h, on.ctl.scoreEnabled()))
        assertEquals(1, on.ctl.homeScore())
        assertEquals(2, on.ctl.awayScore())
    }
}
