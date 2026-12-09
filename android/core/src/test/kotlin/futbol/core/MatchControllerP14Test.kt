package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP14Test.mc.
// Feature: futbol-activity-tracker, Property 14: Number of Periods never below the current Period
//
// minNumPeriods() is k in Playing, Paused, Summary and SaveMenu, k+1 in Halftime and 1 in
// PreMatch; applyNumPeriods(v) is accepted iff max(1, min) <= v <= 4; no accepted value leaves
// numPeriods below the Period, and a new Period never starts above numPeriods.
// Same seeds and op table as the Garmin test.
// Re-expressed: the Garmin "exactly one setSessionFields call carrying v" is exactly one
// updateFacts call (no lifecycle call) whose facts carry numPeriods == v; "no recorder call"
// is no lifecycle call and no updateFacts call.
// **Validates: Requirements 8.5**
class MatchControllerP14Test {
    private class Model {
        var state = Id.PRE_MATCH
        var period = 0
        var numPeriods = 2
        var endedAtHt = false

        fun inSession(): Boolean = state != Id.PRE_MATCH

        fun minNumPeriods(): Int = when (state) {
            Id.PLAYING, Id.PAUSED, Id.SUMMARY, Id.SAVE_MENU -> period
            Id.HALFTIME -> period + 1
            else -> 1
        }

        fun accepts(v: Int): Boolean {
            val lo = maxOf(1, minNumPeriods())
            return v >= lo && v <= 4
        }

        fun reset() {
            endedAtHt = false
            state = Id.PRE_MATCH
            period = 0
        }

        fun button(): Boolean {
            when (state) {
                Id.PRE_MATCH -> {
                    state = Id.PLAYING
                    period = 1
                    return true
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    state = Id.PLAYING
                    period += 1
                    return true
                }
                Id.SUMMARY -> state = Id.SAVE_MENU
                else -> {}
            }
            return false
        }

        fun resumeTap() {
            if (state == Id.PAUSED) state = Id.PLAYING
        }

        fun stopTap() {
            if (state == Id.PAUSED) state = Id.SUMMARY
        }

        fun endHalf() {
            if (state != Id.PLAYING && state != Id.PAUSED) return
            state = if (period < numPeriods) Id.HALFTIME else Id.SUMMARY
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                state = Id.SUMMARY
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
            if (state == Id.SAVE_MENU && success) reset()
        }

        fun appExit() {
            if (state != Id.PRE_MATCH) reset()
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 25
        const val STEPS = 60
        const val SEED = 140000
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state) return "state ${c.getState()} != model ${m.state}"
        if (c.getPeriod() != m.period) return "period ${c.getPeriod()} != model ${m.period}"
        val np = r.settings.numPeriods()
        if (np != m.numPeriods) return "numPeriods $np != model ${m.numPeriods}"
        if (c.minNumPeriods() != m.minNumPeriods()) {
            return "minNumPeriods ${c.minNumPeriods()} != model ${m.minNumPeriods()} " +
                "(state ${m.state}, period ${m.period})"
        }
        if (m.inSession() && m.state != Id.HALFTIME && np < m.period) return "numPeriods $np < current Period ${m.period}"
        if (m.state == Id.HALFTIME && np < m.period + 1) return "numPeriods $np < ${m.period + 1} in Halftime"
        return null
    }

    private fun applyNp(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val v = rng.intIn(0, 5)
        val expect = m.accepts(v)
        val before = r.settings.numPeriods()
        val nCalls = r.rec.calls.size
        val nFacts = r.rec.updateFactsCount
        val ok = c.applyNumPeriods(v)
        val op = "applyNumPeriods $v (state ${m.state}, period ${m.period})"
        if (ok != expect) return "!$op returned $ok, expected $expect"
        if (!ok) {
            if (r.settings.numPeriods() != before) {
                return "!$op rejected but numPeriods $before -> ${r.settings.numPeriods()}"
            }
            if (r.rec.calls.size != nCalls || r.rec.updateFactsCount != nFacts) return "!$op rejected but recorder was called"
            return "$op rejected"
        }
        m.numPeriods = v
        if (m.inSession()) {
            if (r.rec.calls.size != nCalls || r.rec.updateFactsCount != nFacts + 1) {
                return "!$op accepted in Session without exactly one updateFacts"
            }
            if (r.rec.facts?.numPeriods != v) return "!$op session fact numPeriods ${r.rec.facts?.numPeriods}"
        } else if (r.rec.calls.size != nCalls || r.rec.updateFactsCount != nFacts) {
            return "!$op accepted outside a Session but recorder was called"
        }
        return op
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 12) {
            return applyNp(rng, r, m)
        } else if (k < 19) {
            c.onButton()
            if (m.button() && m.period > m.numPeriods) {
                return "!button started Period ${m.period} above numPeriods ${m.numPeriods}"
            }
            if (c.getPeriod() > r.settings.numPeriods()) {
                return "!button: Period ${c.getPeriod()} above numPeriods ${r.settings.numPeriods()}"
            }
            return "button"
        } else if (k < 21) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 23) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 27) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 29) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 32) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 33) {
            val sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            val sInMenu = m.state == Id.SAVE_MENU
            val sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if (sOk != (sInMenu && !sFail)) return "!save returned $sOk (fail $sFail)"
            return "save fail=$sFail"
        } else if (k < 34) {
            val dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            val dInMenu = m.state == Id.SAVE_MENU
            val dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if (dOk != (dInMenu && !dFail)) return "!discard returned $dOk (fail $dFail)"
            return "discard fail=$dFail"
        } else if (k < 35) {
            val len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength $len"
        } else if (k < 37) {
            c.tick(); return "tick"
        } else if (k == 37 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        val ms = rng.intIn(0, 10 * 60000)
        r.time.advance(ms.toLong())
        return "advance $ms"
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            for (s in 1..STEPS) {
                val op = step(rng, r, m)
                if (op.startsWith("!")) fail("Property 14 failed: seed $seed, step $s (${op.substring(1)}): step check")
                compare(r, m)?.let { fail("Property 14 failed: seed $seed, step $s ($op): $it") }
            }
        }
    }

    @Test
    fun numPeriodsMinimumSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun numPeriodsMinimumSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun numPeriodsMinimumSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun numPeriodsMinimumSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
