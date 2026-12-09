package futbol.core

import futbol.core.InputPolicy.Action
import futbol.core.MatchState.Id
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/InputPolicyShootoutPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
//
// For any screen size w, h in [100, 500] and tap (x, y) inside it, onTap(SHOOTOUT, false, ...)
// returns the Kick action for team x < w/2 ? home : away and result y < h/2 ? scored : missed.
// In every state, including FULL_TIME and SHOOTOUT, a locked tap returns NONE and a locked swipe
// keeps the page. onBack is true in PLAYING, PAUSED, HALFTIME, FULL_TIME and SHOOTOUT, locked or
// not. Taps in other states map as before this feature.
// **Validates: Requirements 5.2, 5.10, 6.9, 11.6, 11.7 (extra-time-and-penalties)**
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays
// with Prng(seed).
class InputPolicyShootoutPropertyTest {
    private companion object {
        const val ITERATIONS = 200
        const val SEED_QUAD = 41000
        const val SEED_LOCKED = 42000
        const val SEED_OTHER = 43000
        val ALL_STATES = Id.values().toList()
        val NON_SHOOTOUT = listOf(Id.PRE_MATCH, Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.SUMMARY, Id.SAVE_MENU, Id.FULL_TIME)
        val BACK_CONSUMED = listOf(Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.FULL_TIME, Id.SHOOTOUT)
    }

    // Value in [lo, hi], biased towards both ends.
    private fun coord(rng: Prng, lo: Int, hi: Int): Int =
        when (rng.intIn(0, 3)) {
            0 -> lo
            1 -> hi
            else -> rng.intIn(lo, hi)
        }

    private fun refShootout(x: Int, y: Int, w: Int, h: Int): Action =
        if (x < w / 2) {
            if (y < h / 2) Action.KICK_HOME_SCORED else Action.KICK_HOME_MISSED
        } else {
            if (y < h / 2) Action.KICK_AWAY_SCORED else Action.KICK_AWAY_MISSED
        }

    // Reference model of unlocked taps outside SHOOTOUT, as before this feature.
    private fun refOther(state: Id, page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Boolean): Action =
        when (state) {
            Id.PAUSED -> if (y >= h / 2) Action.END_HALF else if (x < w / 2) Action.RESUME else Action.STOP
            Id.PLAYING -> if (scoreOn && page == 0) (if (x < w / 2) Action.GOAL_HOME else Action.GOAL_AWAY) else Action.NONE
            Id.PRE_MATCH -> Action.DISMISS_REMINDER
            else -> Action.NONE
        }

    private fun desc(state: Id, locked: Boolean, page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Boolean) =
        "onTap($state, $locked, $page, $x, $y, $w, $h, $scoreOn)"

    // Boundaries at x = w/2 - 1, w/2 and y = h/2 - 1, h/2 on one screen.
    private fun checkBoundaries(w: Int, h: Int) {
        val mx = w / 2
        val my = h / 2
        val cases =
            listOf(
                Triple(mx - 1, my - 1, Action.KICK_HOME_SCORED),
                Triple(mx, my - 1, Action.KICK_AWAY_SCORED),
                Triple(mx - 1, my, Action.KICK_HOME_MISSED),
                Triple(mx, my, Action.KICK_AWAY_MISSED),
                Triple(0, 0, Action.KICK_HOME_SCORED),
                Triple(w - 1, 0, Action.KICK_AWAY_SCORED),
                Triple(0, h - 1, Action.KICK_HOME_MISSED),
                Triple(w - 1, h - 1, Action.KICK_AWAY_MISSED),
            )
        for ((x, y, e) in cases) {
            assertEquals(e, InputPolicy.onTap(Id.SHOOTOUT, false, 0, x, y, w, h, true), "Property 14: ${desc(Id.SHOOTOUT, false, 0, x, y, w, h, true)}")
            assertEquals(Action.NONE, InputPolicy.onTap(Id.SHOOTOUT, true, 0, x, y, w, h, true), "Property 14: ${desc(Id.SHOOTOUT, true, 0, x, y, w, h, true)}")
        }
    }

    // Boundary examples on 240x240 and 218x218.
    @Test
    fun shootoutQuadrantBoundaries() {
        checkBoundaries(240, 240)
        checkBoundaries(218, 218)
    }

    // Random unlocked Shootout taps give the quadrant's Kick action.
    @Test
    fun shootoutQuadrantsProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_QUAD + it
            val rng = Prng(seed)
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, 0, h - 1)
            val a = InputPolicy.onTap(Id.SHOOTOUT, false, page, x, y, w, h, scoreOn)
            val e = refShootout(x, y, w, h)
            if (a != e) fail("Property 14 failed: seed=$seed step=0 op=${desc(Id.SHOOTOUT, false, page, x, y, w, h, scoreOn)} returned $a, expected $e")
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }

    // Locked taps are NONE and locked swipes keep the page in every state; onBack is true in the
    // five in-match states, locked or not.
    @Test
    fun shootoutLockAndBackProperty() {
        var seenFullTime = false
        var seenShootout = false
        for (it in 0 until ITERATIONS) {
            val seed = SEED_LOCKED + it
            val rng = Prng(seed)
            val st = ALL_STATES[rng.intIn(0, ALL_STATES.size - 1)]
            if (st == Id.FULL_TIME) seenFullTime = true
            if (st == Id.SHOOTOUT) seenShootout = true
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, 0, h - 1)
            val a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if (a != Action.NONE) fail("Property 14 failed: seed=$seed step=0 op=${desc(st, true, page, x, y, w, h, scoreOn)} returned $a, expected NONE")
            val dir = rng.intIn(0, 3)
            val count = rng.intIn(1, 4)
            val p = rng.intIn(0, count - 1)
            val np = InputPolicy.onSwipe(true, dir, p, count)
            if (np != p) fail("Property 14 failed: seed=$seed step=1 op=onSwipe(true, $dir, $p, $count) returned $np")
            val bs = BACK_CONSUMED[rng.intIn(0, BACK_CONSUMED.size - 1)]
            val locked = rng.bool()
            if (!InputPolicy.onBack(locked, bs)) fail("Property 14 failed: seed=$seed step=2 op=onBack($locked, $bs) returned false")
        }
        for (s in BACK_CONSUMED) {
            assertTrue(InputPolicy.onBack(false, s) && InputPolicy.onBack(true, s), "Property 14: onBack not consumed in state $s")
        }
        assertTrue(seenFullTime && seenShootout, "Property 14: vacuous lock run (FULL_TIME $seenFullTime, SHOOTOUT $seenShootout)")
    }

    // Unlocked taps outside SHOOTOUT match the pre-feature reference model.
    @Test
    fun nonShootoutTapsUnchangedProperty() {
        var runs = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED_OTHER + it
            val rng = Prng(seed)
            val st = NON_SHOOTOUT[rng.intIn(0, NON_SHOOTOUT.size - 1)]
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, 0, h - 1)
            val a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn)
            val e = refOther(st, page, x, y, w, h, scoreOn)
            if (a != e) fail("Property 14 failed: seed=$seed step=0 op=${desc(st, false, page, x, y, w, h, scoreOn)} returned $a, reference $e")
            runs++
        }
        assertEquals(ITERATIONS, runs)
    }
}
