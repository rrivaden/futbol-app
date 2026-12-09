package futbol.core

import futbol.core.InputPolicy.Action
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals

// Port of garmin/test/InputPolicyTest.mc: InputPolicy examples and Property 6
// (in-match-focus-loss-hardening, core part). The two Garmin watchdog splits of Property 6
// (PropertyA/B, seeds 0..49 and 50..99) are one Kotlin test.
class InputPolicyTest {
    private companion object {
        const val W = 240
        const val H = 240
        const val P6_SEED_BASE = 70000
        const val P6_STEPS = 40
        const val P6_TRACES = 100
    }

    private fun tap(s: Id, locked: Boolean, page: Int, x: Int, y: Int, scoreOn: Boolean) =
        InputPolicy.onTap(s, locked, page, x, y, W, H, scoreOn)

    @Test
    fun pausedTapHalves() {
        assertEquals(Action.RESUME, tap(Id.PAUSED, false, 0, 60, 30, false), "paused top-left")
        assertEquals(Action.STOP, tap(Id.PAUSED, false, 0, 180, 30, false), "paused top-right")
        assertEquals(Action.STOP, tap(Id.PAUSED, false, 0, 120, 30, false), "paused top, x = w/2")
        assertEquals(Action.END_HALF, tap(Id.PAUSED, false, 0, 120, 200, false), "paused bottom")
        assertEquals(Action.RESUME, tap(Id.PAUSED, false, 0, 10, 30, true), "paused top, score on, left")
        assertEquals(Action.END_HALF, tap(Id.PAUSED, false, 0, 230, 200, true), "paused bottom, score on, right")
        assertEquals(Action.END_HALF, tap(Id.PAUSED, false, 0, 10, 200, true), "paused bottom, score on, left")
    }

    @Test
    fun scoreTaps() {
        assertEquals(Action.GOAL_HOME, tap(Id.PLAYING, false, 0, 20, 120, true), "playing p0 left")
        assertEquals(Action.GOAL_AWAY, tap(Id.PLAYING, false, 0, 220, 120, true), "playing p0 right")
        assertEquals(Action.NONE, tap(Id.PLAYING, false, 1, 20, 120, true), "playing p1 left")
        assertEquals(Action.NONE, tap(Id.PLAYING, false, 0, 20, 120, false), "playing p0 score off")
        assertEquals(Action.NONE, tap(Id.HALFTIME, false, 0, 20, 120, true), "halftime")
        assertEquals(Action.NONE, tap(Id.SUMMARY, false, 0, 20, 120, true), "summary")
        assertEquals(Action.NONE, tap(Id.SAVE_MENU, false, 0, 20, 120, true), "save menu")
    }

    @Test
    fun preMatchTapDismissesReminder() {
        assertEquals(Action.DISMISS_REMINDER, tap(Id.PRE_MATCH, false, 0, 120, 120, false))
    }

    @Test
    fun lockedTapsAreNone() {
        assertEquals(Action.NONE, tap(Id.PAUSED, true, 0, 120, 30, true), "locked paused top")
        assertEquals(Action.NONE, tap(Id.PAUSED, true, 0, 120, 200, true), "locked paused bottom")
        assertEquals(Action.NONE, tap(Id.PLAYING, true, 0, 20, 120, true), "locked playing left")
        assertEquals(Action.NONE, tap(Id.PLAYING, true, 0, 220, 120, true), "locked playing right")
        assertEquals(Action.NONE, tap(Id.HALFTIME, true, 0, 120, 120, true), "locked halftime")
    }

    @Test
    fun swipePages() {
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 0, 2), "up 0/2")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 1, 2), "up 1/2 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.SWIPE_DOWN, 0, 2), "down 0/2 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.SWIPE_DOWN, 2, 5), "down 2/5")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 4, 5), "up 4/5 wraps")
        assertEquals(1, InputPolicy.onSwipe(false, InputPolicy.SWIPE_RIGHT, 1, 2), "right")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.SWIPE_LEFT, 0, 2), "left")
        assertEquals(0, InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 0, 1), "single page")
        assertEquals(0, InputPolicy.onSwipe(true, InputPolicy.SWIPE_UP, 0, 2), "locked up")
        assertEquals(1, InputPolicy.onSwipe(true, InputPolicy.SWIPE_DOWN, 1, 2), "locked down")
    }

    @Test
    fun backConsumption() {
        assertEquals(true, InputPolicy.onBack(false, Id.PLAYING), "playing")
        assertEquals(true, InputPolicy.onBack(false, Id.PAUSED), "paused")
        assertEquals(true, InputPolicy.onBack(false, Id.HALFTIME), "halftime")
        assertEquals(false, InputPolicy.onBack(false, Id.PRE_MATCH), "pre-match")
        assertEquals(false, InputPolicy.onBack(false, Id.SUMMARY), "summary")
        assertEquals(false, InputPolicy.onBack(false, Id.SAVE_MENU), "save menu")
        assertEquals(true, InputPolicy.onBack(true, Id.PLAYING), "locked playing")
        assertEquals(true, InputPolicy.onBack(true, Id.PAUSED), "locked paused")
        assertEquals(true, InputPolicy.onBack(true, Id.HALFTIME), "locked halftime")
    }

    @Test
    fun consumesUnmapped() {
        assertEquals(false, InputPolicy.consumesUnmapped(Id.PRE_MATCH))
        for (s in listOf(Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.FULL_TIME, Id.SHOOTOUT, Id.SUMMARY, Id.SAVE_MENU)) {
            assertEquals(true, InputPolicy.consumesUnmapped(s), s.name)
        }
    }

    // One random trace over every intent with the lock set at random after every step. After
    // every step consumesUnmapped(state) is true exactly in the Match states, whatever the lock.
    private fun p6Trace(seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val c = r.ctl
        c.applyKnockout(rng.bool())
        c.applyHalfLength(rng.intIn(1, 5))
        for (step in 1..P6_STEPS) {
            val a = rng.intIn(0, 19)
            when (a) {
                0 -> c.onResumeTapped()
                1 -> c.onStopTapped()
                2 -> c.onEndHalfConfirmed()
                3 -> c.onGoal(rng.bool())
                4 -> c.onKick(rng.bool(), rng.bool())
                5 -> c.onExtraTimeChosen()
                6 -> c.onPenaltiesChosen()
                7 -> c.onEndMatchConfirmed()
                8 -> c.onEndShootoutConfirmed()
                9 -> c.onSummaryDone()
                10 -> c.onResumeChosen()
                11 -> c.onSaveChosen()
                12 -> c.onDiscardConfirmed()
                13 -> c.onFullTimeEndMatch()
                14, 15 -> {
                    r.time.advance(1000L * rng.intIn(1, 400))
                    c.tick()
                }
                else -> c.onButton()
            }
            c.setLocked(rng.bool())
            val s = c.getState()
            assertEquals(
                s != Id.PRE_MATCH,
                InputPolicy.consumesUnmapped(s),
                "Property 6 seed $seed step $step action $a state $s locked ${c.isLocked()}",
            )
        }
    }

    // Feature: in-match-focus-loss-hardening, Property 6: In-match input never falls through
    @Test
    fun consumesUnmappedProperty() {
        for (s in Id.values()) {
            for (l in 0..1) {
                assertEquals(s != Id.PRE_MATCH, InputPolicy.consumesUnmapped(s), "state $s locked ${l == 1}")
            }
        }
        for (i in 0 until P6_TRACES) p6Trace(P6_SEED_BASE + i)
    }
}
