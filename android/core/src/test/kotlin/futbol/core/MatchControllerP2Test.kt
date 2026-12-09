package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP2Test.mc.
// Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
//
// The fake recorder is started exactly when a Session exists and the state is not Summary or
// SaveMenu: start() once at kickoff and at each Resume from the SaveMenu, stop() once at each
// Summary entry and in onAppExit(), and no start()/stop() anywhere else. No discard() unless
// Discard was confirmed. A reference model predicts the next state and the start/stop deltas
// of every step. Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.13, 2.11, 2.1, 3.9 (in-match-focus-loss-hardening)**
class MatchControllerP2Test {
    private class Rig {
        val r = ControllerRig()
        val time = r.time
        val rec = r.rec
        val settings = r.settings
        val ctl = r.ctl
        var mState = Id.PRE_MATCH
        var mPeriod = 0
        var mLocked = false
        var mDiscards = 0
        var mEndedAtHt = false
        var mKickoffTimerCalls = -1

        fun inPeriod(): Boolean = mState == Id.PLAYING || mState == Id.PAUSED

        fun toPreMatch() {
            mState = Id.PRE_MATCH
            mPeriod = 0
            mLocked = false
            mEndedAtHt = false
            mKickoffTimerCalls = -1
        }

        fun timerExpected(): Boolean = mState != Id.PRE_MATCH && mState != Id.SUMMARY && mState != Id.SAVE_MENU
    }

    private companion object {
        const val SEED = 20020
        const val STEPS = 60
        const val ITER_PER_TEST = 30
        val OP_NAMES = listOf("button", "resumeTap", "stopTap", "summaryDone", "endHalf", "resume",
            "save", "discard", "goal", "undo", "tick", "setLocked", "advance", "applyHalfLength",
            "applyNumPeriods", "applyPosition", "applyScoreEnabled", "appExit", "failFlags", "endMatch")
    }

    private fun pickOp(rng: Prng): Int {
        val k = rng.intIn(0, 26)
        if (k == 26) return 19
        if (k >= 19) return if (k <= 22) 0 else 4
        if (k == 17 && rng.intIn(0, 4) != 0) return 10
        return k
    }

    // Applies one op; returns the expected [startDelta, stopDelta].
    private fun apply(r: Rig, op: Int, rng: Prng): IntArray {
        val s = r.mState
        var starts = 0
        var stops = 0
        when (op) {
            0 -> {
                when (s) {
                    Id.PRE_MATCH -> if (!r.rec.failCreate) {
                        r.mState = Id.PLAYING
                        r.mPeriod = 1
                        r.mLocked = false
                        starts = 1
                    }
                    Id.PLAYING -> r.mState = Id.PAUSED
                    Id.PAUSED -> r.mState = Id.PLAYING
                    Id.HALFTIME -> {
                        r.mState = Id.PLAYING
                        r.mPeriod += 1
                    }
                    Id.SUMMARY -> r.mState = Id.SAVE_MENU
                    else -> {}
                }
                r.ctl.onButton()
            }
            1 -> {
                if (s == Id.PAUSED && !r.mLocked) r.mState = Id.PLAYING
                r.ctl.onResumeTapped()
            }
            2 -> {
                if (s == Id.PAUSED && !r.mLocked) {
                    r.mState = Id.SUMMARY
                    r.mLocked = false
                    stops = 1
                }
                r.ctl.onStopTapped()
            }
            3 -> {
                if (s == Id.SUMMARY) r.mState = Id.SAVE_MENU
                r.ctl.onSummaryDone()
            }
            4 -> {
                if (r.inPeriod()) {
                    if (r.mPeriod < r.settings.numPeriods()) {
                        r.mState = Id.HALFTIME
                    } else {
                        r.mState = Id.SUMMARY
                        r.mLocked = false
                        stops = 1
                    }
                }
                r.ctl.onEndHalfConfirmed()
            }
            5 -> {
                if (s == Id.SAVE_MENU) {
                    if (r.mEndedAtHt) {
                        r.mState = Id.HALFTIME
                        r.mEndedAtHt = false
                    } else {
                        r.mState = Id.PLAYING
                    }
                    starts = 1
                }
                r.ctl.onResumeChosen()
            }
            6 -> {
                if (s == Id.SAVE_MENU && !r.rec.failSave) r.toPreMatch()
                r.ctl.onSaveChosen()
            }
            7 -> {
                if (s == Id.SAVE_MENU) {
                    r.mDiscards += 1
                    if (!r.rec.failDiscard) r.toPreMatch()
                }
                r.ctl.onDiscardConfirmed()
            }
            8 -> r.ctl.onGoal(rng.bool())
            9 -> r.ctl.onUndoGoal()
            10 -> r.ctl.tick()
            11 -> {
                val on = rng.bool()
                if (!on || s == Id.PLAYING || s == Id.PAUSED || s == Id.HALFTIME) r.mLocked = on
                r.ctl.setLocked(on)
            }
            12 -> r.time.advance(rng.intIn(0, 180000).toLong())
            13 -> r.ctl.applyHalfLength(rng.intIn(0, 61))
            14 -> r.ctl.applyNumPeriods(rng.intIn(0, 5))
            15 -> r.ctl.applyPosition(rng.intIn(-1, 5))
            16 -> r.ctl.applyScoreEnabled(rng.bool())
            17 -> {
                if (s != Id.PRE_MATCH) {
                    stops = 1
                    r.toPreMatch()
                }
                r.ctl.onAppExit()
            }
            19 -> {
                if (s == Id.HALFTIME) {
                    r.mState = Id.SUMMARY
                    r.mLocked = false
                    r.mEndedAtHt = true
                    stops = 1
                }
                r.ctl.onEndMatchConfirmed()
            }
            18 -> {
                r.rec.failCreate = rng.intIn(0, 3) == 0
                r.rec.failSave = rng.intIn(0, 3) == 0
                r.rec.failDiscard = rng.intIn(0, 3) == 0
            }
        }
        return intArrayOf(starts, stops)
    }

    private fun run(first: Int, count: Int) {
        for (it in first until first + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = Rig()
            fun fail(step: Int, op: String, msg: String): Nothing =
                fail("Property 1 failed: seed $seed, step $step ($op): $msg")
            if (r.rec.started) fail(0, "initial", "recorder started in PreMatch")
            for (step in 1..STEPS) {
                val op = pickOp(rng)
                val s0 = r.mState
                val opName = "${OP_NAMES[op]} in $s0"
                val starts0 = r.rec.count("start")
                val stops0 = r.rec.count("stop")
                val exp = apply(r, op, rng)
                val dStart = r.rec.count("start") - starts0
                val dStop = r.rec.count("stop") - stops0
                val st = r.ctl.getState()
                if (st != r.mState) fail(step, opName, "state $st, model ${r.mState}")
                if (dStart != exp[0] || dStop != exp[1]) {
                    fail(step, opName, "start/stop calls +$dStart/+$dStop, expected +${exp[0]}/+${exp[1]}")
                }
                val timerCalls = r.rec.count("start") + r.rec.count("stop")
                if (s0 == Id.PRE_MATCH && st == Id.PLAYING) {
                    r.mKickoffTimerCalls = timerCalls
                } else if (st == Id.SUMMARY || st == Id.PRE_MATCH) {
                    r.mKickoffTimerCalls = -1
                } else if (r.mKickoffTimerCalls >= 0 && timerCalls != r.mKickoffTimerCalls) {
                    fail(step, opName, "start/stop logged between kickoff and the first Summary entry")
                }
                if (r.rec.started != r.timerExpected()) fail(step, opName, "recorder started=${r.rec.started} in $st")
                val discards = r.rec.count("discard")
                if (discards != r.mDiscards) fail(step, opName, "discard calls $discards, confirmed ${r.mDiscards}")
            }
        }
    }

    @Test
    fun recorderMirrorsStateA() = run(0, ITER_PER_TEST)

    @Test
    fun recorderMirrorsStateB() = run(ITER_PER_TEST, ITER_PER_TEST)

    @Test
    fun recorderMirrorsStateC() = run(2 * ITER_PER_TEST, ITER_PER_TEST)

    @Test
    fun recorderMirrorsStateD() = run(3 * ITER_PER_TEST, ITER_PER_TEST)
}
