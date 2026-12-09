package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP7Test.mc.
// Feature: futbol-activity-tracker, Property 7: Exactly one lap per Period played
//
// For any sequence ending in Save, or in an app exit during Halftime, addLap() is called p - 1
// times (p = last Period reached) and the saved session has exactly p laps, Periods 1..p in
// order, each with its Stoppage Time. A Resume after the last End Half adds no lap; End Match
// in Halftime after Period k saves k laps. Same seeds and op tables as the Garmin test.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose` (period, stoppageSec).
// The Garmin "each addLap is preceded by setLapFields" check has no Kotlin counterpart (the
// recorder takes one MatchFacts via updateFacts); the per-lap period/stoppage equality covers
// the facts current at each lap close.
// **Validates: Requirements 5.1, 5.3, 6.8, 6.10, 7.8, 9.3**
class MatchControllerP7Test {
    private class Model {
        var state = Id.PRE_MATCH
        var reason: EndReason? = null
        var period = 0
        var numPeriods = 2
        var halfLen = 45
        var lockedOn = false
        var clockMs = 0L
        var running = false
        val laps = mutableListOf<Pair<Int, Int>>()
        var saved = false

        fun inPeriod(): Boolean = state == Id.PLAYING || state == Id.PAUSED

        fun minNumPeriods(): Int {
            if (inPeriod() || state == Id.SUMMARY || state == Id.SAVE_MENU) return period
            if (state == Id.HALFTIME) return period + 1
            return 1
        }

        fun lapNow(): Pair<Int, Int> {
            val s = clockMs - halfLen * 60000L
            return period to (if (s > 0) (s / 1000).toInt() else 0)
        }

        fun kickoff(p: Int) {
            state = Id.PLAYING
            reason = null
            period = p
            clockMs = 0
            running = true
        }

        fun button() {
            when (state) {
                Id.PRE_MATCH -> {
                    lockedOn = false
                    kickoff(1)
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    laps.add(lapNow())
                    kickoff(period + 1)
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
            if (!inPeriod()) return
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

        fun save(success: Boolean) {
            if (state == Id.SAVE_MENU && success) {
                laps.add(lapNow())
                saved = true
                state = Id.PRE_MATCH
            }
        }

        fun appExitInHalftime() {
            if (state == Id.HALFTIME) {
                laps.add(lapNow())
                saved = true
                lockedOn = false
                state = Id.PRE_MATCH
            }
        }

        fun setLocked(on: Boolean) {
            if (!on) {
                lockedOn = false
            } else if (inPeriod() || state == Id.HALFTIME) {
                lockedOn = true
            }
        }

        fun advance(ms: Long) {
            if (running) clockMs += ms
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 30
        const val STEPS = 50
        const val SEED = 77000
    }

    private fun genAdvance(rng: Prng): Long {
        val kind = rng.intIn(0, 3)
        if (kind == 0) return rng.intIn(0, 1500).toLong()
        if (kind == 3) return rng.intIn(0, 30 * 60000).toLong()
        return rng.intIn(0, 5 * 60000).toLong()
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state) return "state ${c.getState()} != model ${m.state}"
        if (c.getPeriod() != (if (m.saved) 0 else m.period)) return "period ${c.getPeriod()} != model ${m.period}"
        if (c.isLocked() != m.lockedOn) return "locked ${c.isLocked()} != model ${m.lockedOn}"
        if (!m.saved && c.clockMs() != m.clockMs) return "clockMs ${c.clockMs()} != model ${m.clockMs}"
        if (c.minNumPeriods() != m.minNumPeriods()) {
            return "minNumPeriods ${c.minNumPeriods()} != model ${m.minNumPeriods()}"
        }
        if (r.rec.factsAtLapClose.size != m.laps.size) {
            return "closedLaps ${r.rec.factsAtLapClose.size} != model ${m.laps.size}"
        }
        return null
    }

    private fun trySave(r: ControllerRig, m: Model, failIt: Boolean): String {
        r.rec.failSave = failIt
        val inMenu = m.state == Id.SAVE_MENU
        val ok = r.ctl.onSaveChosen()
        r.rec.failSave = false
        m.save(!failIt)
        if (ok != (inMenu && !failIt)) return "!save returned $ok (fail $failIt, menu $inMenu)"
        return "save fail=$failIt"
    }

    private fun setNumPeriods(rng: Prng, r: ControllerRig, m: Model): String {
        val min = m.minNumPeriods()
        if (min > 4) return "numPeriods skipped"
        val v = rng.intIn(min, 4)
        if (!r.ctl.applyNumPeriods(v)) return "!applyNumPeriods $v rejected (min $min)"
        m.numPeriods = v
        return "numPeriods $v"
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model): String {
        val c = r.ctl
        val k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 6) {
            c.onButton(); m.button(); return "button"
        } else if (k < 8) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 10) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 19) {
            return trySave(r, m, true)
        } else if (k < 20) {
            r.rec.failDiscard = true
            val dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            if (dOk) return "!discard returned true with failDiscard"
            return "discard fail"
        } else if (k < 22) {
            val on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked $on"
        } else if (k < 23) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 25) {
            return setNumPeriods(rng, r, m)
        } else if (k < 26) {
            val len = rng.intIn(1, 10)
            if (!c.applyHalfLength(len)) return "!applyHalfLength $len rejected"
            m.halfLen = len
            return "halfLength $len"
        } else if (k < 28) {
            c.tick(); return "tick"
        }
        val ms = genAdvance(rng)
        r.time.advance(ms)
        m.advance(ms)
        return "advance $ms"
    }

    private fun finishStep(
        rng: Prng, r: ControllerRig, m: Model, stopEarly: Boolean, saveFails: Int,
        exitInHalftime: Boolean, endInHalftime: Boolean,
    ): String {
        val c = r.ctl
        if (m.lockedOn) {
            c.setLocked(false); m.setLocked(false)
            return "setLocked false"
        }
        if (rng.intIn(0, 2) == 0) {
            val ms = genAdvance(rng)
            r.time.advance(ms)
            m.advance(ms)
            return "advance $ms"
        }
        when (m.state) {
            Id.PLAYING -> {
                if (stopEarly) { c.onButton(); m.button(); return "button" }
                c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
            }
            Id.PAUSED -> {
                if (stopEarly) { c.onStopTapped(); m.stopTap(); return "stopTap" }
                c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
            }
            Id.HALFTIME -> {
                if (exitInHalftime) { c.onAppExit(); m.appExitInHalftime(); return "appExit" }
                if (endInHalftime) { c.onEndMatchConfirmed(); m.endMatch(); return "endMatch" }
                c.onButton(); m.button(); return "button"
            }
            Id.SUMMARY -> { c.onSummaryDone(); m.summaryDone(); return "summaryDone" }
            Id.SAVE_MENU -> {
                if (!stopEarly && m.reason == EndReason.STOPPED) {
                    c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
                }
                return trySave(r, m, saveFails > 0)
            }
            else -> return "!unexpected state ${m.state}"
        }
    }

    private fun checkLaps(r: ControllerRig, m: Model): String? {
        val closed = r.rec.factsAtLapClose
        val p = m.period
        if (m.laps.size != p) return "model laps ${m.laps.size} != Periods played $p"
        if (closed.size != p) return "closedLaps ${closed.size} != Periods played $p"
        if (r.rec.count("addLap") != p - 1) return "addLap count ${r.rec.count("addLap")} != ${p - 1}"
        for (i in 0 until p) {
            val got = closed[i]?.period to closed[i]?.stoppageSec
            val want = m.laps[i]
            if (got.first != i + 1 || got.first != want.first || got.second != want.second) {
                return "lap $i is $got, expected $want"
            }
        }
        return null
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
            val m = Model()
            fun fail(s: Int, op: String, msg: String): Nothing =
                fail("Property 7 failed: seed $seed, step $s ($op): $msg")
            val np = rng.intIn(1, 4)
            if (!r.ctl.applyNumPeriods(np)) fail(0, "numPeriods $np", "rejected in PreMatch")
            m.numPeriods = np
            val hl = rng.intIn(1, 10)
            r.ctl.applyHalfLength(hl)
            m.halfLen = hl
            r.ctl.onButton()
            m.button()
            compare(r, m)?.let { fail(0, "start", it) }
            var s = 1
            val steps = rng.intIn(0, STEPS)
            while (s <= steps) {
                val op = step(rng, r, m)
                if (op.startsWith("!")) fail(s, op.substring(1), "step check")
                compare(r, m)?.let { fail(s, op, it) }
                s++
            }
            val stopEarly = rng.intIn(0, 3) == 0
            var saveFails = rng.intIn(0, 2)
            val exitInHalftime = rng.intIn(0, 3) == 0
            val endInHalftime = !exitInHalftime && rng.intIn(0, 3) == 0
            val limit = s + 200
            while (!m.saved) {
                if (s > limit) fail(s, "finish", "Match not saved after 200 final steps")
                val op2 = finishStep(rng, r, m, stopEarly, saveFails, exitInHalftime, endInHalftime)
                if (op2 == "save fail=true") saveFails--
                if (op2.startsWith("!")) fail(s, op2.substring(1), "step check")
                compare(r, m)?.let { fail(s, op2, it) }
                s++
            }
            checkLaps(r, m)?.let { fail(s, "after save", it) }
        }
    }

    @Test
    fun lapsPerPeriodSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun lapsPerPeriodSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun lapsPerPeriodSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun lapsPerPeriodSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
