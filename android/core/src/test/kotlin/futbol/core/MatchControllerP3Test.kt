package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP3Test.mc.
// Feature: futbol-activity-tracker, Property 3: Match Clock independence from pauses
//
// While a Period is in progress (Playing, Paused, or Summary/SaveMenu with STOPPED) the Match
// Clock advances by exactly the elapsed fake time; in Halftime and Summary/SaveMenu with
// FINISHED or ENDED_AT_HALFTIME it does not advance. A reference model tracks state, Period,
// endReason, lock and the expected clock. Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.2, 4.6, 4.10, 6.7**
class MatchControllerP3Test {
    private class Model {
        var state = Id.PRE_MATCH
        var reason: EndReason? = null
        var period = 0
        var numPeriods = 2
        var lockedOn = false
        var clockMs = 0L
        var running = false

        fun inProgress(): Boolean = state == Id.PLAYING || state == Id.PAUSED ||
            ((state == Id.SUMMARY || state == Id.SAVE_MENU) && reason == EndReason.STOPPED)

        fun frozen(): Boolean = state == Id.HALFTIME ||
            ((state == Id.SUMMARY || state == Id.SAVE_MENU) &&
                (reason == EndReason.FINISHED || reason == EndReason.ENDED_AT_HALFTIME))

        fun minNumPeriods(): Int = when (state) {
            Id.PLAYING, Id.PAUSED, Id.SUMMARY, Id.SAVE_MENU -> period
            Id.HALFTIME -> period + 1
            else -> 1
        }

        fun kickoff(p: Int) {
            state = Id.PLAYING
            reason = null
            period = p
            clockMs = 0
            running = true
        }

        fun reset() {
            state = Id.PRE_MATCH
            reason = null
            period = 0
            lockedOn = false
            clockMs = 0
            running = false
        }

        fun button() {
            when (state) {
                Id.PRE_MATCH -> {
                    lockedOn = false
                    kickoff(1)
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> kickoff(period + 1)
                Id.SUMMARY -> state = Id.SAVE_MENU
                else -> {}
            }
        }

        fun resumeTap() {
            if (state == Id.PAUSED && !lockedOn) state = Id.PLAYING
        }

        fun stopTap() {
            if (state == Id.PAUSED && !lockedOn) {
                state = Id.SUMMARY
                reason = EndReason.STOPPED
                lockedOn = false
            }
        }

        fun endHalf() {
            if (state != Id.PLAYING && state != Id.PAUSED) return
            running = false
            if (period < numPeriods) {
                state = Id.HALFTIME
            } else {
                state = Id.SUMMARY
                reason = EndReason.FINISHED
                lockedOn = false
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                state = Id.SUMMARY
                reason = EndReason.ENDED_AT_HALFTIME
                lockedOn = false
            }
        }

        fun resumeChosen() {
            if (state == Id.SAVE_MENU && reason == EndReason.ENDED_AT_HALFTIME) {
                state = Id.HALFTIME
                reason = null
                if (numPeriods <= period) numPeriods = period + 1
            } else if (state == Id.SAVE_MENU) {
                state = Id.PLAYING
                reason = null
                running = true
            }
        }

        fun finish(success: Boolean) {
            if (state == Id.SAVE_MENU && success) reset()
        }

        fun setLocked(on: Boolean) {
            if (!on) {
                lockedOn = false
            } else if (state == Id.PLAYING || state == Id.PAUSED || state == Id.HALFTIME) {
                lockedOn = true
            }
        }

        fun appExit() {
            if (state != Id.PRE_MATCH) reset()
        }

        fun advance(ms: Long) {
            if (running) clockMs += ms
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 30
        const val STEPS = 60
        const val SEED = 33000
    }

    private fun genAdvance(rng: Prng): Int {
        val kind = rng.intIn(0, 3)
        if (kind == 0) return rng.intIn(0, 1000)
        if (kind == 3) return rng.intIn(0, 50 * 60000)
        return rng.intIn(0, 10 * 60000)
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state) return "state ${c.getState()} != model ${m.state}"
        if ((m.state == Id.SUMMARY || m.state == Id.SAVE_MENU) && c.endReason() != m.reason) {
            return "endReason ${c.endReason()} != model ${m.reason}"
        }
        if (c.getPeriod() != m.period) return "period ${c.getPeriod()} != model ${m.period}"
        if (c.isLocked() != m.lockedOn) return "lockedOn ${c.isLocked()} != model ${m.lockedOn}"
        if (c.clockMs() != m.clockMs) return "clockMs ${c.clockMs()} != model ${m.clockMs}"
        return null
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 7) {
            c.onButton(); m.button(); return "button"
        } else if (k < 9) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 11) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 19) {
            val sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            val sInMenu = m.state == Id.SAVE_MENU
            val sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if (sOk != (sInMenu && !sFail)) return "!save returned $sOk (fail $sFail)"
            return "save fail=$sFail"
        } else if (k < 20) {
            val dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            val dInMenu = m.state == Id.SAVE_MENU
            val dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if (dOk != (dInMenu && !dFail)) return "!discard returned $dOk (fail $dFail)"
            return "discard fail=$dFail"
        } else if (k < 22) {
            val on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked $on"
        } else if (k < 23) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 24) {
            val min = m.minNumPeriods()
            val v = rng.intIn(min, 4)
            if (!c.applyNumPeriods(v)) return "!applyNumPeriods $v rejected (min $min)"
            m.numPeriods = v
            return "numPeriods $v"
        } else if (k < 25) {
            val len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength $len"
        } else if (k < 27) {
            c.tick(); return "tick"
        } else if (k == 27 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        val ms = genAdvance(rng).toLong()
        val before = c.clockMs()
        r.time.advance(ms)
        m.advance(ms)
        val delta = c.clockMs() - before
        if (m.inProgress() && delta != ms) return "!advance $ms in progress (state ${m.state}): clock delta $delta"
        if (m.frozen() && delta != 0L) return "!advance $ms frozen (state ${m.state}): clock delta $delta"
        return "advance $ms"
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            val np = rng.intIn(1, 4)
            if (!r.ctl.applyNumPeriods(np)) fail("Property 3 failed: seed $seed, step 0 (numPeriods $np): rejected in PreMatch")
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            for (s in 1..STEPS) {
                val op = step(rng, r, m)
                if (op.startsWith("!")) fail("Property 3 failed: seed $seed, step $s (${op.substring(1)}): step check")
                compare(r, m)?.let { fail("Property 3 failed: seed $seed, step $s ($op): $it") }
            }
        }
    }

    @Test
    fun clockIndependenceSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun clockIndependenceSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun clockIndependenceSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun clockIndependenceSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
