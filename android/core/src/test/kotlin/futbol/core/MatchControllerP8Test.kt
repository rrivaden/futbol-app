package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP8Test.mc.
// Feature: futbol-activity-tracker, Property 8: Resume after last End Half continues the clock
//
// For any clock value c at End Half in the last Period, after Resume the clock reads c and then
// advances with time, the Period is unchanged and the recorder is started; periodStats() keeps
// one entry per Period with the reopened Period's playingMs. End Match in Halftime followed by
// Resume returns to Halftime with the clock frozen, one start(), no addLap, GPS off and the
// halftime timer continuing. Final Save closes Periods 1..N in order.
// Same seeds and draw order as the Garmin test (a failed check throws instead of returning false).
// Re-expressed: `closedLaps[j][0]` is `factsAtLapClose[j].period`.
// **Validates: Requirements 6.7, 6.8, 6.10**
class MatchControllerP8Test {
    private class Run(private val seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig(startMs = rng.intIn(0, 1000000).toLong())
        var stepNo = 0
        var op = "init"
        var mState = Id.PRE_MATCH
        var mReason: EndReason? = null
        var mPeriod = 0
        var mClock = 0L
        var mRunning = false
        var mPlay = 0L
        var numPeriods = 1

        fun fail(msg: String): Nothing = fail("Property 8 failed: seed $seed, step $stepNo ($op): $msg")

        fun begin(o: String) {
            stepNo++
            op = o
        }

        fun compare() {
            val c = r.ctl
            if (c.getState() != mState) fail("state ${c.getState()} != model $mState")
            if (c.getPeriod() != mPeriod) fail("period ${c.getPeriod()} != model $mPeriod")
            if (c.clockMs() != mClock) fail("clockMs ${c.clockMs()} != model $mClock")
            if (c.periodPlayingMs() != mPlay) fail("periodPlayingMs ${c.periodPlayingMs()} != model $mPlay")
            if ((mState == Id.SUMMARY || mState == Id.SAVE_MENU) && c.endReason() != mReason) {
                fail("endReason ${c.endReason()} != model $mReason")
            }
        }

        fun advance(ms: Long) {
            begin("advance $ms")
            r.time.advance(ms)
            if (mRunning) mClock += ms
            if (mState == Id.PLAYING) mPlay += ms
            compare()
        }

        fun genAdvance(): Long {
            val kind = rng.intIn(0, 3)
            if (kind == 0) return rng.intIn(0, 1000).toLong()
            if (kind == 3) return rng.intIn(0, 30 * 60000).toLong()
            return rng.intIn(0, 5 * 60000).toLong()
        }

        fun playPhase(steps: Int) {
            val c = r.ctl
            for (i in 0 until steps) {
                val k = rng.intIn(0, 9)
                if (k < 2) {
                    begin("button")
                    c.onButton()
                    mState = if (mState == Id.PLAYING) Id.PAUSED else Id.PLAYING
                    compare()
                } else if (k < 3) {
                    begin("resumeTap")
                    c.onResumeTapped()
                    if (mState == Id.PAUSED) mState = Id.PLAYING
                    compare()
                } else if (k < 4) {
                    begin("tick")
                    c.tick()
                    compare()
                } else if (k < 5 && mState == Id.PAUSED && rng.intIn(0, 2) == 0) {
                    stopAndResume()
                } else {
                    advance(genAdvance())
                }
            }
        }

        fun stopAndResume() {
            val c = r.ctl
            begin("stopTap")
            c.onStopTapped()
            mState = Id.SUMMARY
            mReason = EndReason.STOPPED
            compare()
            advance(genAdvance())
            begin("summaryDone")
            c.onSummaryDone()
            mState = Id.SAVE_MENU
            compare()
            advance(genAdvance())
            begin("resumeChosen (STOPPED)")
            c.onResumeChosen()
            mState = Id.PLAYING
            mReason = null
            compare()
        }

        fun endHalf() {
            begin("endHalf from $mState")
            r.ctl.onEndHalfConfirmed()
            mRunning = false
            if (mPeriod < numPeriods) {
                mState = Id.HALFTIME
            } else {
                mState = Id.SUMMARY
                mReason = EndReason.FINISHED
            }
            compare()
        }

        fun checkStats(n: Int) {
            val all = r.ctl.periodStats()
            if (all.size != n) fail("periodStats size ${all.size} != $n")
            val last = all[n - 1]
            if (last.period != mPeriod) fail("last periodStats period ${last.period} != $mPeriod")
            if (last.playingMs != mPlay) fail("last periodStats playingMs ${last.playingMs} != model $mPlay")
        }

        fun resumeAfterLastEndHalf() {
            val c = r.ctl
            val frozen = mClock
            val playBefore = mPlay
            val laps = r.rec.count("addLap")
            checkStats(numPeriods)
            advance(genAdvance())
            begin("summaryDone (FINISHED)")
            c.onSummaryDone()
            mState = Id.SAVE_MENU
            compare()
            advance(genAdvance())
            if (rng.intIn(0, 3) == 0) {
                begin("failed save")
                r.rec.failSave = true
                val ok = c.onSaveChosen()
                r.rec.failSave = false
                if (ok) fail("save returned true with failSave")
                compare()
                advance(genAdvance())
            }
            if (c.clockMs() != frozen) fail("clock moved in Summary/SaveMenu: ${c.clockMs()} != $frozen")
            begin("resumeChosen (FINISHED)")
            c.onResumeChosen()
            mState = Id.PLAYING
            mReason = null
            mRunning = true
            compare()
            if (c.clockMs() != frozen) fail("clock after Resume ${c.clockMs()} != frozen $frozen")
            if (c.getPeriod() != numPeriods) fail("period after Resume ${c.getPeriod()} != $numPeriods")
            if (c.endReason() != null) fail("endReason not cleared after Resume")
            if (!r.rec.started) fail("recorder not started after Resume")
            if (r.rec.count("addLap") != laps) fail("addLap called on Resume")
            if (mPlay != playBefore) fail("model playing time changed")
            checkStats(numPeriods)
            val ms = rng.intIn(1, 10 * 60000).toLong()
            advance(ms)
            if (c.clockMs() != frozen + ms) fail("clock after Resume+$ms is ${c.clockMs()}, expected ${frozen + ms}")
            if (c.periodPlayingMs() != playBefore + ms) {
                fail("playingMs after Resume+$ms is ${c.periodPlayingMs()}, expected ${playBefore + ms}")
            }
            checkStats(numPeriods)
        }

        fun endMatchAndResume() {
            val c = r.ctl
            val frozen = mClock
            val ht = c.halftimeMs()
            val laps = r.rec.count("addLap")
            val starts = r.rec.count("start")
            begin("endMatch")
            c.onEndMatchConfirmed()
            mState = Id.SUMMARY
            mReason = EndReason.ENDED_AT_HALFTIME
            compare()
            checkStats(mPeriod)
            advance(genAdvance())
            if (c.halftimeMs() != 0L) fail("halftimeMs ${c.halftimeMs()} outside Halftime")
            begin("summaryDone (ENDED_AT_HALFTIME)")
            c.onSummaryDone()
            mState = Id.SAVE_MENU
            compare()
            advance(genAdvance())
            begin("resumeChosen (ENDED_AT_HALFTIME)")
            c.onResumeChosen()
            mState = Id.HALFTIME
            mReason = null
            compare()
            checkStats(mPeriod)
            if (c.clockMs() != frozen || c.endReason() != null) {
                fail("after Resume: clock ${c.clockMs()} (frozen $frozen), endReason ${c.endReason()}")
            }
            if (!r.rec.started || r.rec.count("start") != starts + 1 || r.rec.count("addLap") != laps) {
                fail("recorder started=${r.rec.started}, start +${r.rec.count("start") - starts}, addLap +" +
                    "${r.rec.count("addLap") - laps} on Resume to Halftime (expected started, +1, +0)")
            }
            if (r.gps.enabled) fail("GPS on after Resume to Halftime")
            if (c.halftimeMs() != ht) fail("halftimeMs after Resume ${c.halftimeMs()} != $ht at End Match")
            val ms = rng.intIn(1, 5 * 60000).toLong()
            advance(ms)
            if (c.halftimeMs() != ht + ms) fail("halftimeMs after Resume+$ms is ${c.halftimeMs()}, expected ${ht + ms}")
        }

        fun run() {
            val c = r.ctl
            numPeriods = rng.intIn(1, 4)
            begin("numPeriods $numPeriods")
            if (!c.applyNumPeriods(numPeriods)) fail("rejected in PreMatch")
            c.applyHalfLength(rng.intIn(1, 60))
            begin("kickoff")
            c.onButton()
            mState = Id.PLAYING
            mPeriod = 1
            mRunning = true
            compare()
            for (p in 1..numPeriods) {
                if (p > 1) {
                    advance(genAdvance())
                    if (rng.intIn(0, 1) == 0) endMatchAndResume()
                    begin("button (next Period)")
                    c.onButton()
                    mState = Id.PLAYING
                    mPeriod = p
                    mClock = 0
                    mRunning = true
                    mPlay = 0
                    compare()
                }
                playPhase(rng.intIn(1, 12))
                endHalf()
            }
            val rounds = rng.intIn(1, 3)
            for (i in 0 until rounds) {
                resumeAfterLastEndHalf()
                playPhase(rng.intIn(0, 10))
                endHalf()
            }
            begin("summaryDone + save")
            c.onSummaryDone()
            mState = Id.SAVE_MENU
            compare()
            checkStats(numPeriods)
            if (!c.onSaveChosen()) fail("save failed")
            val laps = r.rec.factsAtLapClose
            if (laps.size != numPeriods) fail("closed laps ${laps.size} != $numPeriods")
            for (j in laps.indices) {
                if (laps[j]?.period != j + 1) fail("lap $j period ${laps[j]?.period} != ${j + 1}")
            }
            if (r.rec.count("addLap") != numPeriods - 1) {
                fail("addLap count ${r.rec.count("addLap")} != ${numPeriods - 1}")
            }
        }
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 25
        const val SEED = 88000
    }

    private fun run(from: Int, count: Int) {
        for (it in from until from + count) Run(SEED + it).run()
    }

    @Test
    fun resumeAfterLastEndHalfSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun resumeAfterLastEndHalfSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun resumeAfterLastEndHalfSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun resumeAfterLastEndHalfSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
