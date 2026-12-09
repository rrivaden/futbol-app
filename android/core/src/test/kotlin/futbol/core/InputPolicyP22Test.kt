package futbol.core

import futbol.core.InputPolicy.Action
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/InputPolicyP22Test.mc.
// Feature: futbol-activity-tracker, Property 22: Lock gating
//
// For any sequence of taps and swipes while `locked` is true, controller state, score and page
// index are unchanged. For any Physical Button press while locked in Playing or Paused, the
// transition is the same as unlocked.
// **Validates: Requirements 2.9, 7.4, 7.7**
//
// Part 1 (policy): random locked inputs give tap NONE, the same page and back consumed.
// Part 2 (controller twins): A locked gets buttons, taps, swipes, back, time and raw tap
// intents; B unlocked gets only the buttons and time. After every step A equals B and a model
// of the button transitions. The Garmin "full recorder call log" comparison is re-expressed as
// the lifecycle call log plus the last MatchFacts. The four Garmin watchdog splits (4 x 25
// seeds) are one Kotlin test over the same 100 seeds.
class InputPolicyP22Test {
    private companion object {
        const val POLICY_ITERATIONS = 300
        const val ITERATIONS = 100
        const val STEPS = 40
        const val SEED = 220000
    }

    /** Controller rig plus the per-view UI state the delegate keeps. */
    private class Rig(startMs: Long) {
        val r = ControllerRig(startMs = startMs)
        val ctl get() = r.ctl
        var page = 0
        var prompts = 0
        var reminderDismissed = false
        var exited = false

        fun pageCount(): Int = when (ctl.getState()) {
            Id.PLAYING -> 2
            Id.SUMMARY -> 1 + ctl.periodStats().size
            else -> 1
        }

        fun button() {
            if (ctl.endHalfDue()) prompts += 1
            ctl.onButton()
        }

        fun tap(x: Int, y: Int, w: Int, h: Int) {
            when (InputPolicy.onTap(ctl.getState(), ctl.isLocked(), page, x, y, w, h, ctl.scoreEnabled())) {
                Action.RESUME -> ctl.onResumeTapped()
                Action.STOP -> ctl.onStopTapped()
                Action.GOAL_HOME -> ctl.onGoal(true)
                Action.GOAL_AWAY -> ctl.onGoal(false)
                Action.DISMISS_REMINDER -> reminderDismissed = true
                Action.END_HALF -> ctl.onEndHalfConfirmed()
                else -> {}
            }
        }

        fun swipe(dir: Int) {
            if (dir == InputPolicy.SWIPE_RIGHT) {
                back()
                return
            }
            page = InputPolicy.onSwipe(ctl.isLocked(), dir, page, pageCount())
        }

        fun back() {
            if (InputPolicy.onBack(ctl.isLocked(), ctl.getState())) return
            when (ctl.getState()) {
                Id.SUMMARY -> ctl.onSummaryDone()
                Id.PRE_MATCH -> {
                    exited = true
                    ctl.onAppExit()
                }
                else -> {}
            }
        }

        fun advance(ms: Long) {
            r.time.advance(ms)
            ctl.tick()
        }
    }

    /** Reference model of the button transitions. */
    private class Model {
        var state = Id.PLAYING
        var period = 1

        fun button() {
            when (state) {
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    state = Id.PLAYING
                    period += 1
                }
                else -> {}
            }
        }
    }

    @Test
    fun lockGatingPolicy() {
        val states = listOf(Id.PRE_MATCH, Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.SUMMARY, Id.SAVE_MENU)
        for (it in 0 until POLICY_ITERATIONS) {
            val seed = SEED + 900000 + it
            val rng = Prng(seed)
            val st = states[rng.intIn(0, states.size - 1)]
            val w = rng.intIn(1, 400)
            val h = rng.intIn(1, 400)
            val x = rng.intIn(-20, w + 20)
            val y = rng.intIn(-20, h + 20)
            val pageCount = rng.intIn(0, 6)
            val page = rng.intIn(0, pageCount + 1)
            val scoreOn = rng.bool()
            val dir = rng.intIn(0, 5)
            val a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if (a != Action.NONE) fail("seed $seed: locked tap gave action $a")
            val p = InputPolicy.onSwipe(true, dir, page, pageCount)
            if (p != page) fail("seed $seed: locked swipe changed page to $p")
            if (!InputPolicy.onBack(true, st)) fail("seed $seed: locked back not consumed")
        }
    }

    private fun compare(a: Rig, b: Rig, m: Model): String? {
        val ca = a.ctl
        val cb = b.ctl
        if (ca.getState() != m.state || ca.getPeriod() != m.period) {
            return "A state/period ${ca.getState()}/${ca.getPeriod()} != model ${m.state}/${m.period}"
        }
        if (cb.getState() != m.state || cb.getPeriod() != m.period) {
            return "B state/period ${cb.getState()}/${cb.getPeriod()} != model ${m.state}/${m.period}"
        }
        if (a.prompts != b.prompts || ca.endHalfDue() != cb.endHalfDue()) return "button prompt differs"
        if (!ca.isLocked()) return "A unlocked without a hold"
        if (ca.endReason() != cb.endReason()) return "endReason differs"
        if (ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs() || ca.halftimeMs() != cb.halftimeMs()) {
            return "clock differs: A ${ca.clockMs()} B ${cb.clockMs()}"
        }
        if (ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore() || ca.scoreEnabled() != cb.scoreEnabled()) {
            return "score differs"
        }
        if (a.page != b.page) return "page ${a.page} != ${b.page}"
        if (a.reminderDismissed || a.exited) return "reminder dismissed / app exited"
        if (a.r.alr.endOfHalfCount != b.r.alr.endOfHalfCount || a.r.alr.goalTickCount != b.r.alr.goalTickCount) {
            return "alerts differ"
        }
        val ga = a.r.gps
        val gb = b.r.gps
        if (ga.enabled != gb.enabled || ga.enableCalls != gb.enableCalls || ga.disableCalls != gb.disableCalls) {
            return "GPS differs"
        }
        val ra = a.r.rec
        val rb = b.r.rec
        if (ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved ||
            ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs()
        ) return "recorder status differs"
        if (ra.calls != rb.calls) return "recorder calls differ: A ${ra.calls} B ${rb.calls}"
        if (ra.facts != rb.facts) return "facts differ: A ${ra.facts} B ${rb.facts}"
        return null
    }

    private fun prefix(rng: Prng, a: Rig, b: Rig, m: Model) {
        val rigs = listOf(a, b)
        val scoreOn = rng.intIn(0, 3) != 0
        for (rg in rigs) {
            rg.ctl.applyScoreEnabled(scoreOn)
            rg.button() // kickoff
            rg.ctl.applyNumPeriods(4)
        }
        val n = rng.intIn(0, 8)
        for (k in 0 until n) {
            val op = rng.intIn(0, 4)
            val ms = rng.intIn(0, 120000).toLong()
            val home = rng.bool()
            for (rg in rigs) {
                val c = rg.ctl
                if (op == 0) {
                    c.onGoal(home)
                } else if (op == 1) {
                    c.onButton()
                } else if (op == 2 && c.getState() != Id.HALFTIME && c.getPeriod() < 4) {
                    c.onEndHalfConfirmed()
                } else {
                    rg.advance(ms)
                }
            }
            if (op == 1) {
                m.button()
            } else if (op == 2 && m.state != Id.HALFTIME && m.period < 4) {
                m.state = Id.HALFTIME
            }
        }
        val startPage = rng.intIn(0, a.pageCount() - 1)
        a.page = startPage
        b.page = startPage
    }

    private fun step(rng: Prng, a: Rig, b: Rig, m: Model, counts: IntArray): String {
        val k = rng.intIn(0, 19)
        if (k < 4) {
            a.button()
            b.button()
            m.button()
            counts[0]++
            return "button"
        } else if (k < 10) {
            val w = rng.intIn(200, 280)
            val h = rng.intIn(200, 280)
            val x = rng.intIn(0, w - 1)
            val y = rng.intIn(0, h - 1)
            val st = a.ctl.getState()
            if (InputPolicy.onTap(st, false, a.page, x, y, w, h, a.ctl.scoreEnabled()) != Action.NONE) counts[1]++
            a.tap(x, y, w, h)
            return "tap ($x,$y) ${w}x$h page ${a.page} state $st"
        } else if (k < 14) {
            val dir = rng.intIn(0, 3)
            if ((dir == InputPolicy.SWIPE_UP || dir == InputPolicy.SWIPE_DOWN) && a.pageCount() > 1) counts[2]++
            a.swipe(dir)
            return "swipe $dir"
        } else if (k < 15) {
            a.back()
            return "back"
        } else if (k < 17) {
            val r = rng.intIn(0, 3)
            when (r) {
                0 -> a.ctl.onResumeTapped()
                1 -> a.ctl.onStopTapped()
                else -> a.ctl.onGoal(r == 2)
            }
            counts[3]++
            return "raw tap intent $r"
        }
        val ms = (if (rng.intIn(0, 3) == 0) rng.intIn(0, 1000) else rng.intIn(0, 30 * 60000)).toLong()
        a.advance(ms)
        b.advance(ms)
        return "advance $ms"
    }

    @Test
    fun lockGatingControllerTwins() {
        val counts = IntArray(4)
        val startStates = IntArray(3)
        for (it in 0 until ITERATIONS) {
            val seed = SEED + it
            val rng = Prng(seed)
            val t0 = rng.intIn(0, 1000000).toLong()
            val a = Rig(t0)
            val b = Rig(t0)
            val m = Model()
            prefix(rng, a, b, m)
            when (a.ctl.getState()) {
                Id.PLAYING -> startStates[0]++
                Id.PAUSED -> startStates[1]++
                Id.HALFTIME -> startStates[2]++
                else -> {}
            }
            a.ctl.setLocked(true)
            compare(a, b, m)?.let { fail("Property 22 failed: seed $seed, step 0 (prefix + lock): $it") }
            for (s in 1..STEPS) {
                val op = step(rng, a, b, m, counts)
                compare(a, b, m)?.let { fail("Property 22 failed: seed $seed, step $s ($op): $it") }
            }
        }
        assertTrue(
            counts.all { it > 0 } && startStates[0] > 0 && startStates[1] > 0,
            "Property 22: vacuous run (counts ${counts.toList()}, starts ${startStates.toList()})",
        )
    }
}
