package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP9Test.mc.
// Feature: futbol-activity-tracker, Property 9: Kickoff resets
//
// For any transition Halftime->Playing (and the first kickoff), the Period increments by 1,
// clock, stoppage, playing time and halftime timer read 0, GPS is enabled and the Session
// timer started; a probe then checks the clock runs and the end-of-half alert is re-armed
// (none 1 ms before Half Length, exactly one at it). Same seeds and op table as the Garmin test.
// **Validates: Requirements 4.7, 10.6**
class MatchControllerP9Test {
    private class Model {
        var state = Id.PRE_MATCH
        var reason: EndReason? = null
        var period = 0
        var numPeriods = 2
        var lockedOn = false
        var endedAtHt = false

        fun minNumPeriods(): Int = when (state) {
            Id.PLAYING, Id.PAUSED, Id.SUMMARY, Id.SAVE_MENU -> period
            Id.HALFTIME -> period + 1
            else -> 1
        }

        fun buttonIsKickoff(): Boolean = state == Id.PRE_MATCH || state == Id.HALFTIME

        fun reset() {
            endedAtHt = false
            state = Id.PRE_MATCH
            reason = null
            period = 0
            lockedOn = false
        }

        fun button() {
            when (state) {
                Id.PRE_MATCH -> {
                    state = Id.PLAYING
                    period = 1
                    lockedOn = false
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    state = Id.PLAYING
                    period += 1
                }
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
                endedAtHt = true
            }
        }

        fun resumeChosen() {
            if (state == Id.SAVE_MENU && endedAtHt) {
                state = Id.HALFTIME
                reason = null
                endedAtHt = false
                if (numPeriods <= period) numPeriods = period + 1
            } else if (state == Id.SAVE_MENU) {
                state = Id.PLAYING
                reason = null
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
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 30
        const val STEPS = 60
        const val SEED = 99000
    }

    private fun checkKickoff(r: ControllerRig, expectedPeriod: Int): String? {
        val c = r.ctl
        if (c.getState() != Id.PLAYING) return "state ${c.getState()} != PLAYING"
        if (c.getPeriod() != expectedPeriod) return "period ${c.getPeriod()} != $expectedPeriod"
        if (c.clockMs() != 0L) return "clockMs ${c.clockMs()} != 0"
        if (c.stoppageMs() != 0L) return "stoppageMs ${c.stoppageMs()} != 0"
        if (c.periodPlayingMs() != 0L) return "periodPlayingMs ${c.periodPlayingMs()} != 0"
        if (c.halftimeMs() != 0L) return "halftimeMs ${c.halftimeMs()} != 0"
        if (!r.gps.enabled) return "GPS not enabled"
        if (!r.rec.started) return "Session timer not started"
        return null
    }

    private fun probeAlert(r: ControllerRig): String? {
        val c = r.ctl
        val limit = r.settings.halfLength() * 60000L
        val before = r.alr.endOfHalfCount
        r.time.advance(limit - 1)
        c.tick()
        if (c.clockMs() != limit - 1) return "clock not running: ${c.clockMs()} != ${limit - 1}"
        if (r.alr.endOfHalfCount != before) return "alert fired before Half Length"
        r.time.advance(1)
        c.tick()
        if (r.alr.endOfHalfCount != before + 1) {
            return "alert not re-armed: ${r.alr.endOfHalfCount - before} alerts at crossing"
        }
        return null
    }

    private fun genAdvance(rng: Prng): Long {
        val kind = rng.intIn(0, 3)
        if (kind == 0) return rng.intIn(0, 1000).toLong()
        if (kind == 3) return rng.intIn(0, 50 * 60000).toLong()
        return rng.intIn(0, 10 * 60000).toLong()
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model, kicks: IntArray): String {
        val c = r.ctl
        val k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 10) {
            if (!m.buttonIsKickoff()) {
                c.onButton(); m.button(); return "button"
            }
            val fromHalftime = m.state == Id.HALFTIME
            val expected = if (fromHalftime) m.period + 1 else 1
            c.onButton()
            m.button()
            val op = if (fromHalftime) "kickoff halftime" else "kickoff prematch"
            checkKickoff(r, expected)?.let { return "!$op: $it" }
            if (fromHalftime) kicks[0] += 1
            if (rng.intIn(0, 3) != 0) {
                probeAlert(r)?.let { return "!$op probe: $it" }
                return "$op +probe"
            }
            return op
        } else if (k < 11) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 12) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 17) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 18) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 19) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 20) {
            val sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            return "save fail=$sFail"
        } else if (k < 21) {
            val dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            return "discard fail=$dFail"
        } else if (k < 23) {
            val on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked $on"
        } else if (k < 24) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 25) {
            val min = m.minNumPeriods()
            val v = rng.intIn(min, 4)
            if (!c.applyNumPeriods(v)) return "!applyNumPeriods $v rejected (min $min)"
            m.numPeriods = v
            return "numPeriods $v"
        } else if (k < 27) {
            val len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength $len"
        } else if (k < 29) {
            c.tick(); return "tick"
        } else if (k < 31) {
            val over = r.settings.halfLength() * 60000L + rng.intIn(0, 10 * 60000)
            r.time.advance(over)
            c.tick()
            return "overrun $over"
        } else if (k == 31 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        val ms = genAdvance(rng)
        r.time.advance(ms)
        if (rng.bool()) c.tick()
        return "advance $ms"
    }

    private fun run(from: Int, count: Int) {
        val kicks = intArrayOf(0)
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            val np = rng.intIn(1, 4)
            if (!r.ctl.applyNumPeriods(np)) fail("Property 9 failed: seed $seed, step 0: numPeriods $np rejected")
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            for (s in 1..STEPS) {
                val op = step(rng, r, m, kicks)
                if (op.startsWith("!")) fail("Property 9 failed: seed $seed, step $s (${op.substring(1)}): kickoff check")
                if (r.ctl.getState() != m.state) {
                    fail("Property 9 failed: seed $seed, step $s ($op): state ${r.ctl.getState()} != model ${m.state}")
                }
                if (r.ctl.getPeriod() != m.period) {
                    fail("Property 9 failed: seed $seed, step $s ($op): period ${r.ctl.getPeriod()} != model ${m.period}")
                }
            }
        }
        if (kicks[0] == 0) fail("Property 9: no Halftime kickoff in seeds ${SEED + from}..${SEED + from + count - 1}")
    }

    @Test
    fun kickoffResetsSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun kickoffResetsSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun kickoffResetsSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun kickoffResetsSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
