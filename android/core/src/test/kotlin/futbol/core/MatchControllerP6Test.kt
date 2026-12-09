package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP6Test.mc.
// Feature: futbol-activity-tracker, Property 6: End-of-half alert fires once per crossing
//
// Within one Period (including pauses), alerts.endOfHalf() is called exactly once if the clock
// reached L*60000 and never otherwise; a Half Length change above the current clock re-arms it.
// The reference model counts the expected endOfHalf calls (alert raised on tick only); state,
// Period, clock, lock and endHalfDue must also agree. Same seeds and op table as the Garmin test.
// **Validates: Requirements 4.2, 8.5**
class MatchControllerP6Test {
    private class Model {
        var state = Id.PRE_MATCH
        var reason: EndReason? = null
        var period = 0
        var numPeriods = 2
        var lockedOn = false
        var clockMs = 0L
        var running = false
        var halfLen = 45
        var fired = false
        var expected = 0
        var crossingStart = 0

        fun arm() {
            fired = false
            crossingStart = expected
        }

        fun kickoff(p: Int) {
            state = Id.PLAYING
            reason = null
            period = p
            clockMs = 0
            running = true
            arm()
        }

        fun reset() {
            state = Id.PRE_MATCH
            reason = null
            period = 0
            lockedOn = false
            clockMs = 0
            running = false
            arm()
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

        fun setHalfLength(v: Int) {
            halfLen = v
            if (v * 60000L > clockMs) arm()
        }

        fun tick() {
            if (running && !fired && clockMs >= halfLen * 60000L) {
                fired = true
                expected += 1
            }
        }

        fun advance(ms: Long) {
            if (running) clockMs += ms
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 30
        const val STEPS = 80
        const val SEED = 66000
    }

    private fun genAdvance(rng: Prng, m: Model): Long {
        val kind = rng.intIn(0, 3)
        if (kind == 0) return rng.intIn(0, 2000).toLong()
        if (kind == 1) return rng.intIn(0, 30000).toLong()
        val toBoundary = m.halfLen * 60000L - m.clockMs + rng.intIn(-2000, 2000)
        return if (toBoundary > 0) toBoundary else rng.intIn(0, 2000).toLong()
    }

    private fun genHalfLength(rng: Prng, m: Model): Int {
        val clockMin = (m.clockMs / 60000).toInt()
        val v = if (rng.bool()) clockMin + rng.intIn(1, 3) else rng.intIn(1, if (clockMin > 1) clockMin else 1)
        return if (v > 60) 60 else v
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (r.alr.endOfHalfCount != m.expected) {
            return "endOfHalfCount ${r.alr.endOfHalfCount} != model ${m.expected} " +
                "(clock ${m.clockMs}, L ${m.halfLen}, state ${m.state})"
        }
        if (c.getState() != m.state) return "state ${c.getState()} != model ${m.state}"
        if (c.getPeriod() != m.period) return "period ${c.getPeriod()} != model ${m.period}"
        if (c.clockMs() != m.clockMs) return "clockMs ${c.clockMs()} != model ${m.clockMs}"
        if (c.isLocked() != m.lockedOn) return "locked ${c.isLocked()} != model ${m.lockedOn}"
        val due = m.state == Id.PLAYING && m.clockMs >= m.halfLen * 60000L
        if (c.endHalfDue() != due) {
            return "endHalfDue ${c.endHalfDue()} != model $due (clock ${m.clockMs}, L ${m.halfLen})"
        }
        return null
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val k = rng.intIn(0, 40)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 5) {
            c.onButton(); m.button(); return "button"
        } else if (k < 6) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 7) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 9) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 10) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 11) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 12) {
            val ok = if (rng.intIn(0, 1) == 0) c.onSaveChosen() else c.onDiscardConfirmed()
            val inMenu = m.state == Id.SAVE_MENU
            m.finish(true)
            if (ok != inMenu) return "!finish returned $ok (in SaveMenu $inMenu)"
            return "save/discard"
        } else if (k < 13) {
            val on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked $on"
        } else if (k < 17) {
            val v = genHalfLength(rng, m)
            if (!c.applyHalfLength(v)) return "!applyHalfLength $v rejected"
            m.setHalfLength(v)
            return "halfLength $v at clock ${m.clockMs}"
        } else if (k < 29) {
            val before = r.alr.endOfHalfCount
            c.tick()
            m.tick()
            if (m.running && m.clockMs >= m.halfLen * 60000L && r.alr.endOfHalfCount - m.crossingStart != 1) {
                return "!tick at clock ${m.clockMs} >= L ${m.halfLen}: alerts this crossing " +
                    "${r.alr.endOfHalfCount - m.crossingStart}"
            }
            return "tick (alerts +${r.alr.endOfHalfCount - before})"
        }
        val ms = genAdvance(rng, m)
        r.time.advance(ms)
        m.advance(ms)
        return "advance $ms"
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            val np = rng.intIn(1, 3)
            if (!r.ctl.applyNumPeriods(np)) fail("Property 6 failed: seed $seed, step 0: numPeriods $np rejected")
            m.numPeriods = np
            val len = rng.intIn(1, 3)
            if (!r.ctl.applyHalfLength(len)) fail("Property 6 failed: seed $seed, step 0: halfLength $len rejected")
            m.setHalfLength(len)
            for (s in 1..STEPS) {
                val op = step(rng, r, m)
                if (op.startsWith("!")) fail("Property 6 failed: seed $seed, step $s (${op.substring(1)}): step check")
                compare(r, m)?.let { fail("Property 6 failed: seed $seed, step $s ($op): $it") }
            }
        }
    }

    @Test
    fun endOfHalfAlertSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun endOfHalfAlertSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun endOfHalfAlertSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun endOfHalfAlertSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
