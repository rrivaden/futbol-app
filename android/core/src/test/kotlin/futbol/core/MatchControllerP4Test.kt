package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP4Test.mc.
// Feature: futbol-activity-tracker, Property 4: Playing Time bounded by Match Clock and frozen while paused
//
// For any sequence and any Period, 0 <= periodPlayingMs <= clockMs, and between two steps where
// the state is not Playing, periodPlayingMs and totalPlayingMs do not change (except when
// Save/Discard resets to PreMatch). clockMs, periodPlayingMs and totalPlayingMs equal an
// independent reference model; totalPlayingMs is the sum of periodStats().playingMs.
// Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.3, 4.6, 5.2**
class MatchControllerP4Test {
    private class Model {
        var state = Id.PRE_MATCH
        var period = 0
        var numPeriods = 2
        var lockedOn = false
        var finished = false
        var endedAtHt = false
        var clockMs = 0L
        var clockRunning = false
        var plays = mutableListOf<Long>()

        fun advance(ms: Long) {
            if (clockRunning) clockMs += ms
            if (state == Id.PLAYING) plays[plays.size - 1] = plays[plays.size - 1] + ms
        }

        fun button() {
            when (state) {
                Id.PRE_MATCH -> {
                    period = 1
                    plays = mutableListOf(0L)
                    clockMs = 0
                    clockRunning = true
                    lockedOn = false
                    finished = false
                    state = Id.PLAYING
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    period += 1
                    plays.add(0L)
                    clockMs = 0
                    clockRunning = true
                    state = Id.PLAYING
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
                finished = false
                lockedOn = false
                state = Id.SUMMARY
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endHalf() {
            if (state != Id.PLAYING && state != Id.PAUSED) return
            clockRunning = false
            if (period < numPeriods) {
                state = Id.HALFTIME
            } else {
                finished = true
                lockedOn = false
                state = Id.SUMMARY
            }
        }

        fun endMatchHt() {
            if (state == Id.HALFTIME) {
                endedAtHt = true
                lockedOn = false
                state = Id.SUMMARY
            }
        }

        fun resumeChosen() {
            if (state != Id.SAVE_MENU) return
            if (endedAtHt) {
                endedAtHt = false
                if (numPeriods <= period) numPeriods = period + 1
                state = Id.HALFTIME
                return
            }
            if (finished) clockRunning = true
            finished = false
            state = Id.PLAYING
        }

        fun endMatch() {
            if (state != Id.SAVE_MENU) return
            state = Id.PRE_MATCH
            period = 0
            plays = mutableListOf()
            clockMs = 0
            clockRunning = false
            lockedOn = false
            finished = false
            endedAtHt = false
        }

        fun setLocked(on: Boolean) {
            if (on && state != Id.PLAYING && state != Id.PAUSED && state != Id.HALFTIME) return
            lockedOn = on
        }

        fun applyNumPeriods(v: Int) {
            var min = 1
            if (state == Id.PLAYING || state == Id.PAUSED || state == Id.SUMMARY || state == Id.SAVE_MENU) {
                min = period
            } else if (state == Id.HALFTIME) {
                min = period + 1
            }
            if (v >= min && v >= 1 && v <= 4) numPeriods = v
        }

        fun periodPlayingMs(): Long = if (plays.isNotEmpty()) plays.last() else 0L

        fun totalPlayingMs(): Long? = if (state == Id.PRE_MATCH) null else plays.sum()
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 25
        const val STEPS = 40
        const val SEED = 4000
    }

    private fun genAdvance(rng: Prng): Int {
        val k = rng.intIn(0, 3)
        if (k == 0) return 0
        if (k == 1) return rng.intIn(1, 5000)
        return rng.intIn(0, 600000)
    }

    private fun applyOp(rng: Prng, r: ControllerRig, m: Model): String {
        val k = rng.intIn(0, 16)
        val c = r.ctl
        when (k) {
            16 -> { c.onEndMatchConfirmed(); m.endMatchHt(); return "endMatch" }
            0, 1, 2, 3 -> { c.onButton(); m.button(); return "button" }
            4 -> { c.onResumeTapped(); m.resumeTap(); return "resumeTap" }
            5 -> { c.onStopTapped(); m.stopTap(); return "stopTap" }
            6 -> { c.onSummaryDone(); m.summaryDone(); return "summaryDone" }
            7, 8 -> { c.onEndHalfConfirmed(); m.endHalf(); return "endHalf" }
            9 -> { c.onResumeChosen(); m.resumeChosen(); return "resumeChosen" }
            10 -> {
                if (rng.bool()) {
                    c.onSaveChosen(); m.endMatch(); return "save"
                }
                c.onDiscardConfirmed(); m.endMatch(); return "discard"
            }
            11 -> { c.tick(); return "tick" }
            12 -> {
                val on = rng.bool()
                c.setLocked(on); m.setLocked(on)
                return "setLocked($on)"
            }
            13 -> {
                val hl = rng.intIn(1, 60)
                c.applyHalfLength(hl)
                return "applyHalfLength($hl)"
            }
            14 -> {
                val np = rng.intIn(0, 5)
                c.applyNumPeriods(np); m.applyNumPeriods(np)
                return "applyNumPeriods($np)"
            }
        }
        return "advance"
    }

    private fun runRange(from: Int, count: Int) {
        for (it in from until from + count) runOne(SEED + it)
    }

    private fun runOne(seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val m = Model()
        var prevState = r.ctl.getState()
        var prevP = r.ctl.periodPlayingMs()
        var prevT = r.ctl.totalPlayingMs()
        for (step in 0 until STEPS) {
            val adv = genAdvance(rng).toLong()
            r.time.advance(adv)
            m.advance(adv)
            val op = "+${adv}ms " + applyOp(rng, r, m)
            fun fail(msg: String): Nothing = fail("Property 4 failed: seed $seed, step $step ($op): $msg")
            val st = r.ctl.getState()
            val c = r.ctl.clockMs()
            val p = r.ctl.periodPlayingMs()
            val t = r.ctl.totalPlayingMs()
            if (st != m.state) fail("state $st != model ${m.state}")
            if (p < 0 || p > c) fail("periodPlayingMs $p outside [0, clockMs $c]")
            if (c != m.clockMs) fail("clockMs $c != model ${m.clockMs}")
            if (p != m.periodPlayingMs()) fail("periodPlayingMs $p != model ${m.periodPlayingMs()}")
            if (t != m.totalPlayingMs()) fail("totalPlayingMs $t != model ${m.totalPlayingMs()}")
            if (t != null) {
                val sum = r.ctl.periodStats().sumOf { it.playingMs }
                if (sum != t) fail("totalPlayingMs $t != sum of periodStats $sum")
            }
            val matchEnded = st == Id.PRE_MATCH && prevState != Id.PRE_MATCH
            if (prevState != Id.PLAYING && st != Id.PLAYING && !matchEnded) {
                if (p != prevP) fail("periodPlayingMs changed while not Playing: $prevP -> $p")
                if (t != prevT) fail("totalPlayingMs changed while not Playing: $prevT -> $t")
            }
            prevState = st
            prevP = p
            prevT = t
        }
    }

    @Test
    fun playingTimeBoundsSeeds0() = runRange(0, ITERATIONS_PER_TEST)

    @Test
    fun playingTimeBoundsSeeds1() = runRange(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun playingTimeBoundsSeeds2() = runRange(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun playingTimeBoundsSeeds3() = runRange(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun playingTimeBoundsSeeds4() = runRange(4 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
