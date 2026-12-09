package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP10Test.mc.
// Feature: futbol-activity-tracker, Property 10: GPS enablement by state
//
// For any sequence, the fake GPS is enabled in Playing and Paused, disabled in Halftime and
// after Save, Discard or onAppExit. A reference model tracks state, Period, lock and the
// expected GPS flag; PreMatch GPS is the app's (simulated by a direct gps.enable()), and the
// controller must not touch it until kickoff. Summary/SaveMenu keep GPS on.
// Same seeds (100000 + iteration) and op table as the Garmin test.
// **Validates: Requirements 6.5, 6.6, 10.6**
class MatchControllerP10Test {
    private class Model {
        var state = Id.PRE_MATCH
        var period = 0
        var numPeriods = 2
        var endedAtHt = false
        var lockedOn = false
        var gps = false

        fun minNumPeriods(): Int = when (state) {
            Id.PLAYING, Id.PAUSED, Id.SUMMARY, Id.SAVE_MENU -> period
            Id.HALFTIME -> period + 1
            else -> 1
        }

        fun reset() {
            endedAtHt = false
            state = Id.PRE_MATCH
            period = 0
            lockedOn = false
        }

        fun kickoff(p: Int) {
            state = Id.PLAYING
            period = p
            lockedOn = false
            gps = true
        }

        fun button(createOk: Boolean) {
            when (state) {
                Id.PRE_MATCH -> if (createOk) kickoff(1)
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    state = Id.PLAYING
                    period += 1
                    gps = true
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
                lockedOn = false
            }
        }

        fun endHalf() {
            if (state != Id.PLAYING && state != Id.PAUSED) return
            if (period < numPeriods) {
                state = Id.HALFTIME
                gps = false
            } else {
                state = Id.SUMMARY
                lockedOn = false
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                state = Id.SUMMARY
                lockedOn = false
                endedAtHt = true
            }
        }

        fun resumeChosen() {
            if (state == Id.SAVE_MENU && endedAtHt) {
                state = Id.HALFTIME
                endedAtHt = false
                if (numPeriods <= period) numPeriods = period + 1
            } else if (state == Id.SAVE_MENU) {
                state = Id.PLAYING
            }
        }

        fun finish(success: Boolean) {
            if (state == Id.SAVE_MENU && success) {
                gps = false
                reset()
            }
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
            gps = false
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 30
        const val STEPS = 60
        const val SEED = 100000
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state) return "state ${c.getState()} != model ${m.state}"
        if (c.getPeriod() != m.period) return "period ${c.getPeriod()} != model ${m.period}"
        if (c.isLocked() != m.lockedOn) return "lockedOn ${c.isLocked()} != model ${m.lockedOn}"
        val on = r.gps.enabled
        if ((m.state == Id.PLAYING || m.state == Id.PAUSED) && !on) return "GPS off in state ${m.state}"
        if (m.state == Id.HALFTIME && on) return "GPS on in Halftime"
        if (on != m.gps) return "GPS $on != model ${m.gps} (state ${m.state})"
        return null
    }

    // Returns the op description, or an error prefixed with "!" when a step's own check fails.
    private fun step(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val k = rng.intIn(0, 43)
        if (k >= 42) {
            val fromHalftime = m.state == Id.HALFTIME
            c.onEndMatchConfirmed()
            m.endMatch()
            if (fromHalftime && r.gps.enabled) return "!GPS on after End Match"
            return "endMatch"
        } else if (k < 7) {
            val cFail = m.state == Id.PRE_MATCH && rng.intIn(0, 3) == 0
            r.rec.failCreate = cFail
            c.onButton()
            r.rec.failCreate = false
            m.button(!cFail)
            return "button createFail=$cFail"
        } else if (k < 9) {
            c.onResumeTapped()
            m.resumeTap()
            return "resumeTap"
        } else if (k < 11) {
            c.onStopTapped()
            m.stopTap()
            return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed()
            m.endHalf()
            return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone()
            m.summaryDone()
            return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen()
            m.resumeChosen()
            return "resumeChosen"
        } else if (k < 20) {
            val sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            val sInMenu = m.state == Id.SAVE_MENU
            val sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if (sOk != (sInMenu && !sFail)) return "!save returned $sOk (fail $sFail)"
            if (sOk && r.gps.enabled) return "!GPS on after successful save"
            return "save fail=$sFail"
        } else if (k < 22) {
            val dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            val dInMenu = m.state == Id.SAVE_MENU
            val dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if (dOk != (dInMenu && !dFail)) return "!discard returned $dOk (fail $dFail)"
            if (dOk && r.gps.enabled) return "!GPS on after successful discard"
            return "discard fail=$dFail"
        } else if (k < 24) {
            val on = rng.bool()
            c.setLocked(on)
            m.setLocked(on)
            return "setLocked $on"
        } else if (k < 25) {
            c.onGoal(rng.bool())
            return "goal"
        } else if (k < 26) {
            c.onUndoGoal()
            return "undo"
        } else if (k < 27) {
            val min = m.minNumPeriods()
            val v = rng.intIn(min, 4)
            if (!c.applyNumPeriods(v)) return "!applyNumPeriods $v rejected (min $min)"
            m.numPeriods = v
            return "numPeriods $v"
        } else if (k < 28) {
            val len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength $len"
        } else if (k < 29) {
            val pos = rng.intIn(0, 4)
            c.applyPosition(pos)
            return "position $pos"
        } else if (k < 30) {
            val sc = rng.bool()
            c.applyScoreEnabled(sc)
            return "scoreEnabled $sc"
        } else if (k < 33) {
            c.tick()
            return "tick"
        } else if (k < 34 && m.state == Id.PRE_MATCH) {
            r.gps.enable()
            m.gps = true
            return "app PreMatch gps.enable"
        } else if (k == 34 && rng.intIn(0, 3) == 0) {
            c.onAppExit()
            m.appExit()
            if (r.gps.enabled) return "!GPS on after onAppExit"
            return "appExit"
        }
        val ms = rng.intIn(0, 600000)
        r.time.advance(ms.toLong())
        return "advance $ms"
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            val np = rng.intIn(1, 4)
            if (!r.ctl.applyNumPeriods(np)) fail("Property 10 failed: seed $seed, step 0 (numPeriods $np): rejected in PreMatch")
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            compare(r, m)?.let { fail("Property 10 failed: seed $seed, step 0 (initial): $it") }
            for (s in 1..STEPS) {
                val op = step(rng, r, m)
                if (op.startsWith("!")) fail("Property 10 failed: seed $seed, step $s (${op.substring(1)}): step check")
                compare(r, m)?.let { fail("Property 10 failed: seed $seed, step $s ($op): $it") }
            }
        }
    }

    @Test
    fun gpsEnablementSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun gpsEnablementSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun gpsEnablementSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun gpsEnablementSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
