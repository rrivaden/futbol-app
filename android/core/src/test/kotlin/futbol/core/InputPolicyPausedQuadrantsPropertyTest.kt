package futbol.core

import futbol.core.InputPolicy.Action
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/InputPolicyPausedQuadrantsPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 4: Paused quadrant layout (C5)
//
// For any screen size w, h in [100, 500], page, scoreOn and unlocked Paused tap (x, y):
//   (a) y >= h/2: END_HALF; (b) y < h/2 and x >= w/2: STOP.
// Twin rigs: END_HALF from a Paused tap, confirmed, leaves the controller exactly as Match Menu
// End Half does (state, Period, end reason, recorder calls and facts, GPS); declined, nothing
// changes; a top-right STOP tap equals onStopTapped().
// **Validates: Requirements 2.7, 2.9, 3.8**
//
// Feature: match-clock-and-labels-fix, Property 5: Paused button, lock, hold and back; other
// states' taps. **Validates: Requirements 3.7**
//
// Twin iterations raised from the Garmin 40 to 100; the recorder call-log comparison also
// compares the last MatchFacts (re-expressed Garmin field calls).
class InputPolicyPausedQuadrantsPropertyTest {
    private companion object {
        const val ITERATIONS = 300
        const val SEED_BOTTOM = 22000
        const val SEED_TOP_RIGHT = 23000
        const val SEED_TOP_LEFT = 25000
        const val SEED_LOCKED = 26000
        const val SEED_OTHER = 27000
        const val TWIN_ITERATIONS = 100
        const val SEED_TWIN = 28000
        val STATES = listOf(Id.PRE_MATCH, Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.SUMMARY, Id.SAVE_MENU)
        val NON_PAUSED = listOf(Id.PRE_MATCH, Id.PLAYING, Id.HALFTIME, Id.SUMMARY, Id.SAVE_MENU)
    }

    private fun tap(page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Boolean) =
        InputPolicy.onTap(Id.PAUSED, false, page, x, y, w, h, scoreOn)

    private fun coord(rng: Prng, lo: Int, hi: Int): Int = when (rng.intIn(0, 3)) {
        0 -> lo
        1 -> hi
        else -> rng.intIn(lo, hi)
    }

    private fun desc(page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Boolean) =
        "onTap(PAUSED, false, $page, $x, $y, $w, $h, $scoreOn)"

    private fun refNonPaused(state: Id, page: Int, x: Int, w: Int, scoreOn: Boolean): Action = when (state) {
        Id.PLAYING -> if (scoreOn && page == 0) (if (x < w / 2) Action.GOAL_HOME else Action.GOAL_AWAY) else Action.NONE
        Id.PRE_MATCH -> Action.DISMISS_REMINDER
        else -> Action.NONE
    }

    private fun checkBoundaries(w: Int, h: Int) {
        val mx = w / 2
        val my = h / 2
        val cases = listOf(
            Triple(mx - 1, my - 1, Action.RESUME),
            Triple(mx, my - 1, Action.STOP),
            Triple(0, my - 1, Action.RESUME),
            Triple(w - 1, my - 1, Action.STOP),
            Triple(0, my, Action.END_HALF),
            Triple(mx - 1, my, Action.END_HALF),
            Triple(mx, my, Action.END_HALF),
            Triple(w - 1, my, Action.END_HALF),
        )
        for ((x, y, e) in cases) assertEquals(e, tap(0, x, y, w, h, false), "Property 4: ${desc(0, x, y, w, h, false)}")
    }

    private class QRig(startMs: Long, numPeriods: Int, halfLen: Int) {
        val r = ControllerRig(startMs = startMs)
        val ctl get() = r.ctl

        init {
            ctl.applyNumPeriods(numPeriods)
            ctl.applyHalfLength(halfLen)
        }

        fun pass(ms: Long) {
            r.time.advance(ms)
            ctl.tick()
        }

        fun pausedTap(x: Int, y: Int, w: Int, h: Int, confirm: Boolean): Action {
            val a = InputPolicy.onTap(ctl.getState(), ctl.isLocked(), 0, x, y, w, h, ctl.scoreEnabled())
            when {
                a == Action.RESUME -> ctl.onResumeTapped()
                a == Action.STOP -> ctl.onStopTapped()
                a == Action.END_HALF && confirm -> ctl.onEndHalfConfirmed()
            }
            return a
        }
    }

    private fun toPaused(rng: Prng, rigs: List<QRig>) {
        for (rg in rigs) rg.ctl.onButton() // kickoff
        val n = rng.intIn(0, 6)
        for (k in 0 until n) {
            val op = rng.intIn(0, 3)
            val ms = rng.intIn(0, 120000).toLong()
            val home = rng.bool()
            val hw = rng.intIn(0, 60000).toLong()
            for (rg in rigs) {
                val c = rg.ctl
                if (op == 0) {
                    rg.pass(ms)
                } else if (op == 1) {
                    c.onGoal(home)
                } else if (op == 2 && c.getState() == Id.PLAYING) {
                    c.onButton()
                    rg.pass(ms)
                    c.onButton()
                } else if (op == 3 && !c.isLastPeriod()) {
                    c.onEndHalfConfirmed()
                    rg.pass(hw)
                    c.onButton()
                }
            }
        }
        val pw = rng.intIn(0, 30000).toLong()
        for (rg in rigs) {
            rg.ctl.onButton() // Paused
            rg.pass(pw)
        }
    }

    private fun same(a: QRig, b: QRig): String? {
        val ca = a.ctl
        val cb = b.ctl
        if (ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod() || ca.endReason() != cb.endReason()) {
            return "state/period/reason ${ca.getState()}/${ca.getPeriod()}/${ca.endReason()} != " +
                "${cb.getState()}/${cb.getPeriod()}/${cb.endReason()}"
        }
        if (ca.clockMs() != cb.clockMs() || ca.summaryElapsedMs() != cb.summaryElapsedMs()) return "clock/elapsed differ"
        val ga = a.r.gps
        val gb = b.r.gps
        if (ga.enabled != gb.enabled || ga.enableCalls != gb.enableCalls || ga.disableCalls != gb.disableCalls) {
            return "GPS differs"
        }
        if (a.r.rec.calls != b.r.rec.calls) return "recorder log ${a.r.rec.calls} != ${b.r.rec.calls}"
        if (a.r.rec.facts != b.r.rec.facts) return "facts ${a.r.rec.facts} != ${b.r.rec.facts}"
        return null
    }

    @Test
    fun pausedQuadrantsConcrete() {
        for ((x, y, e) in listOf(Triple(60, 150, Action.END_HALF), Triple(200, 200, Action.END_HALF), Triple(180, 70, Action.STOP))) {
            assertEquals(e, tap(0, x, y, 240, 240, false), "Property 4: ${desc(0, x, y, 240, 240, false)}")
        }
    }

    @Test
    fun pausedQuadrantBoundaries() {
        for ((w, h) in listOf(240 to 240, 218 to 218, 241 to 241, 176 to 280, 280 to 176)) checkBoundaries(w, h)
    }

    @Test
    fun pausedQuadrantTwinRigs() {
        var halftime = 0
        var finished = 0
        for (it in 0 until TWIN_ITERATIONS) {
            val seed = SEED_TWIN + it
            val rng = Prng(seed)
            val t0 = rng.intIn(0, 100000).toLong()
            val np = rng.intIn(1, 4)
            val hl = rng.intIn(1, 5)
            val a = QRig(t0, np, hl) // Paused END_HALF tap, confirmed
            val b = QRig(t0, np, hl) // Match Menu End Half
            val c = QRig(t0, np, hl) // Paused END_HALF tap, declined
            val d = QRig(t0, np, hl) // untouched reference for c
            val e = QRig(t0, np, hl) // top-right STOP tap
            val f = QRig(t0, np, hl) // onStopTapped()
            toPaused(rng, listOf(a, b, c, d, e, f))
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val x = rng.intIn(0, w - 1)
            val y = rng.intIn(h / 2, h - 1)
            val tag = "seed $seed ($x,$y) ${w}x$h "
            var act = a.pausedTap(x, y, w, h, true)
            b.ctl.onEndHalfConfirmed()
            assertEquals(Action.END_HALF, act, "Property 4: $tag")
            assertNull(same(a, b), "Property 4: ${tag}confirmed End half vs Match Menu")
            if (a.ctl.getState() == Id.HALFTIME) {
                halftime++
            } else if (a.ctl.endReason() == MatchState.EndReason.FINISHED) {
                finished++
            }
            c.pausedTap(x, y, w, h, false)
            assertNull(same(c, d), "Property 4: ${tag}declined End half changed the controller")
            assertEquals(Id.PAUSED, c.ctl.getState(), "Property 4: ${tag}declined state")
            val sx = rng.intIn(w / 2, w - 1)
            val sy = rng.intIn(0, h / 2 - 1)
            act = e.pausedTap(sx, sy, w, h, true)
            f.ctl.onStopTapped()
            assertEquals(Action.STOP, act, "Property 4: seed $seed top-right ($sx,$sy)")
            assertNull(same(e, f), "Property 4: seed $seed top-right vs onStopTapped")
            assertEquals(MatchState.EndReason.STOPPED, e.ctl.endReason())
            val ms = rng.intIn(1, 60000).toLong()
            a.pass(ms)
            b.pass(ms)
            e.pass(ms)
            f.pass(ms)
            assertNull(same(a, b) ?: same(e, f), "Property 4: ${tag}after $ms ms")
        }
        assertTrue(halftime > 0 && finished > 0, "Property 4: vacuous twin run (halftime $halftime, finished $finished)")
    }

    @Test
    fun pausedBottomHalfNotStopProperty() {
        for (it in 0 until ITERATIONS) {
            val seed = SEED_BOTTOM + it
            val rng = Prng(seed)
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, h / 2, h - 1)
            val a = tap(page, x, y, w, h, scoreOn)
            if (a != Action.END_HALF) fail("Property 4 failed: seed $seed, ${desc(page, x, y, w, h, scoreOn)} returned $a")
        }
    }

    @Test
    fun pausedTopRightNotResumeProperty() {
        for (it in 0 until ITERATIONS) {
            val seed = SEED_TOP_RIGHT + it
            val rng = Prng(seed)
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, w / 2, w - 1)
            val y = coord(rng, 0, h / 2 - 1)
            val a = tap(page, x, y, w, h, scoreOn)
            if (a != Action.STOP) fail("Property 4 failed: seed $seed, ${desc(page, x, y, w, h, scoreOn)} returned $a")
        }
    }

    @Test
    fun pausedTopLeftResumeConcrete() {
        for ((x, y) in listOf(60 to 70, 119 to 119, 0 to 0)) {
            assertEquals(Action.RESUME, tap(0, x, y, 240, 240, false), "Property 5: ${desc(0, x, y, 240, 240, false)}")
        }
        assertTrue(InputPolicy.onBack(false, Id.PAUSED) && InputPolicy.onBack(true, Id.PAUSED), "Property 5: onBack in PAUSED")
    }

    @Test
    fun pausedTopLeftResumeProperty() {
        for (it in 0 until ITERATIONS) {
            val seed = SEED_TOP_LEFT + it
            val rng = Prng(seed)
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w / 2 - 1)
            val y = coord(rng, 0, h / 2 - 1)
            val a = tap(page, x, y, w, h, scoreOn)
            if (a != Action.RESUME) fail("Property 5 failed: seed $seed, ${desc(page, x, y, w, h, scoreOn)} returned $a")
        }
    }

    @Test
    fun lockedTapsNoneProperty() {
        for (it in 0 until ITERATIONS) {
            val seed = SEED_LOCKED + it
            val rng = Prng(seed)
            val st = STATES[rng.intIn(0, STATES.size - 1)]
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, 0, h - 1)
            val a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if (a != Action.NONE) fail("Property 5 failed: seed $seed, onTap($st, true, $page, $x, $y, $w, $h, $scoreOn) returned $a")
            val locked = rng.bool()
            if (!InputPolicy.onBack(locked, Id.PAUSED)) fail("Property 5 failed: seed $seed, onBack($locked, PAUSED) false")
        }
    }

    @Test
    fun nonPausedTapsUnchangedProperty() {
        for (it in 0 until ITERATIONS) {
            val seed = SEED_OTHER + it
            val rng = Prng(seed)
            val st = NON_PAUSED[rng.intIn(0, NON_PAUSED.size - 1)]
            val w = rng.intIn(100, 500)
            val h = rng.intIn(100, 500)
            val page = rng.intIn(0, 3)
            val scoreOn = rng.bool()
            val x = coord(rng, 0, w - 1)
            val y = coord(rng, 0, h - 1)
            val a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn)
            val e = refNonPaused(st, page, x, w, scoreOn)
            if (a != e) fail("Property 5 failed: seed $seed, onTap($st, false, $page, $x, $y, $w, $h, $scoreOn) returned $a, reference $e")
        }
    }
}
