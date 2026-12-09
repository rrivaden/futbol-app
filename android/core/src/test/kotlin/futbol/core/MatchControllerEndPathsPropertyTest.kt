package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerEndPathsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 13: Every end path freezes Elapsed and Resume round-trips
//
// One iteration drives a Match to one end path (seed index mod 7): 0 Stop (STOPPED), 1 End half
// on the last regulation half with Knockout off (FINISHED), 2 End match in FULL_TIME (FINISHED),
// 3 End match in regulation Halftime, 4 in the ET Break, 5 in ET Halftime (ENDED_AT_HALFTIME),
// 6 End shootout (ENDED_AT_SHOOTOUT). summaryElapsedMs() stays frozen in SUMMARY and SAVE_MENU;
// Resume returns to the right state; Elapsed is live again.
// **Validates: Requirements 1.3, 2.10, 6.5, 7.5-7.9, 11.5 (extra-time-and-penalties)**
class MatchControllerEndPathsPropertyTest {
    private companion object {
        const val SEED_BASE = 61300
        const val PATHS = 7
        const val ITERATIONS = 100
    }

    private class EpRun(val seed: Int, val path: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        var step = 0
        val halfLen: Int
        val etLen: Int
        var bkAtEnd: Periods.BreakKind? = null
        var brkAtEnd = -1L

        init {
            halfLen = rng.intIn(1, 45)
            etLen = rng.intIn(1, halfLen)
            ctl.applyHalfLength(halfLen)
            ctl.applyEtLength(etLen)
            ctl.applyScoreEnabled(rng.bool())
            ctl.applyKnockout(path != 1)
        }

        fun fail(msg: String): Nothing =
            fail("seed $seed path $path step $step state ${ctl.getState()} period ${ctl.getPeriod()}: $msg")

        fun advanceTick(maxSec: Int) {
            step++
            r.time.advance(1000L * (rng.next() % maxSec) + 1)
            ctl.tick()
        }

        fun playPeriod() {
            if (ctl.getState() == Id.HALFTIME) advanceTick(600)
            val p = ctl.getPeriod()
            ctl.onButton()
            if (ctl.getState() != Id.PLAYING || ctl.getPeriod() != p + 1) fail("kickoff")
            val n = rng.intIn(1, 4)
            for (i in 0 until n) {
                advanceTick(halfLen * 40)
                if (rng.next() % 3 == 0) ctl.onButton()
                if (ctl.scoreEnabled() && rng.bool()) ctl.onGoal(rng.bool())
            }
        }

        fun endHalf(want: Id) {
            step++
            ctl.onEndHalfConfirmed()
            if (ctl.getState() != want) fail("End half, want $want")
        }

        fun toFullTime(withEt: Boolean) {
            playPeriod()
            endHalf(Id.HALFTIME)
            playPeriod()
            endHalf(Id.FULL_TIME)
            if (withEt) {
                ctl.onExtraTimeChosen()
                if (ctl.getState() != Id.HALFTIME) fail("ET")
                playPeriod()
                endHalf(Id.HALFTIME)
                playPeriod()
                endHalf(Id.FULL_TIME)
            }
        }

        fun endInBreak() {
            advanceTick(600)
            bkAtEnd = ctl.breakKind()
            brkAtEnd = ctl.halftimeMs()
            ctl.onEndMatchConfirmed()
        }

        fun reachEnd() {
            when (path) {
                0 -> {
                    val k = rng.intIn(1, 4)
                    for (p in 1 until k) {
                        playPeriod()
                        endHalf(if (p == 2) Id.FULL_TIME else Id.HALFTIME)
                        if (p == 2) ctl.onExtraTimeChosen()
                    }
                    playPeriod()
                    if (ctl.getState() == Id.PLAYING) ctl.onButton()
                    ctl.onStopTapped()
                }
                1 -> {
                    playPeriod()
                    endHalf(Id.HALFTIME)
                    playPeriod()
                    endHalf(Id.SUMMARY)
                }
                2 -> {
                    toFullTime(rng.bool())
                    advanceTick(300)
                    ctl.onEndMatchConfirmed()
                }
                3 -> {
                    playPeriod()
                    endHalf(Id.HALFTIME)
                    endInBreak()
                }
                4, 5 -> {
                    toFullTime(false)
                    ctl.onExtraTimeChosen()
                    if (ctl.getState() != Id.HALFTIME) fail("ET Break")
                    if (path == 5) {
                        playPeriod()
                        endHalf(Id.HALFTIME)
                    }
                    endInBreak()
                }
                else -> {
                    toFullTime(rng.bool())
                    ctl.onPenaltiesChosen()
                    if (ctl.getState() != Id.SHOOTOUT) fail("Penalties")
                    val kicks = rng.next() % 12
                    for (i in 0 until kicks) {
                        step++
                        if (rng.next() % 5 == 0) ctl.onUndoKick() else ctl.onKick(rng.bool(), rng.bool())
                    }
                    ctl.onEndShootoutConfirmed()
                }
            }
            if (ctl.getState() != Id.SUMMARY) fail("no SUMMARY")
        }

        fun wantReason(): EndReason = when {
            path == 0 -> EndReason.STOPPED
            path <= 2 -> EndReason.FINISHED
            path == 6 -> EndReason.ENDED_AT_SHOOTOUT
            else -> EndReason.ENDED_AT_HALFTIME
        }

        fun holdFrozen(frozen: Long?, what: String) {
            val n = rng.intIn(1, 4)
            for (i in 0 until n) {
                advanceTick(3600)
                val e = ctl.summaryElapsedMs()
                if (e != frozen) fail("$what: elapsed $e != frozen $frozen")
            }
        }

        fun run() {
            reachEnd()
            val frozen = r.rec.elapsedMs()
            if (frozen == null || ctl.endReason() != wantReason()) fail("end reason ${ctl.endReason()}")
            val period = ctl.getPeriod()
            val clock = ctl.clockMs()
            val bk = bkAtEnd
            val brk = brkAtEnd
            val np = ctl.numPeriods()
            val sh = ctl.shootout()
            val kh = sh?.kicks(true) ?: -1
            val ka = sh?.kicks(false) ?: -1
            val ksz = sh?.size() ?: -1
            if (ctl.summaryElapsedMs() != frozen) fail("SUMMARY elapsed")
            holdFrozen(frozen, "SUMMARY")
            ctl.onSummaryDone()
            if (ctl.getState() != Id.SAVE_MENU) fail("SAVE_MENU")
            holdFrozen(frozen, "SAVE_MENU")
            val calls = r.rec.calls.size
            val gpsCalls = r.gps.enableCalls + r.gps.disableCalls
            val reason = ctl.endReason()
            step++
            ctl.onResumeChosen()
            if (ctl.getPeriod() != period || ctl.endReason() != null) fail("Resume period ${ctl.getPeriod()} / reason ${ctl.endReason()}")
            val st = ctl.getState()
            if (reason == EndReason.STOPPED || reason == EndReason.FINISHED) {
                if (st != Id.PLAYING || !r.gps.enabled) fail("Resume not PLAYING with GPS on")
                if (reason == EndReason.FINISHED && ctl.clockMs() != clock) fail("clock ${ctl.clockMs()} != frozen $clock")
                val c0 = ctl.clockMs()
                val d = 1000L + rng.next() % 60000
                r.time.advance(d)
                ctl.tick()
                if (ctl.clockMs() != c0 + d) fail("clock not running")
            } else if (reason == EndReason.ENDED_AT_HALFTIME) {
                if (st != Id.HALFTIME || ctl.breakKind() != bk || ctl.halftimeMs() != brk || ctl.numPeriods() != np) {
                    fail("Resume HALFTIME kind ${ctl.breakKind()} / $bk break ${ctl.halftimeMs()} / $brk n ${ctl.numPeriods()} / $np")
                }
                val d2 = 1000L + rng.next() % 60000
                r.time.advance(d2)
                ctl.tick()
                if (ctl.halftimeMs() != brk + d2) fail("Break timer not continuing")
            } else {
                val sh2 = ctl.shootout()
                if (st != Id.SHOOTOUT || sh2 == null || sh2.size() != ksz || sh2.kicks(true) != kh || sh2.kicks(false) != ka) {
                    fail("Resume SHOOTOUT kicks")
                }
            }
            if (reason == EndReason.ENDED_AT_HALFTIME || reason == EndReason.ENDED_AT_SHOOTOUT) {
                if (r.rec.calls.subList(calls, r.rec.calls.size) != listOf("start") ||
                    r.gps.enableCalls + r.gps.disableCalls != gpsCalls
                ) fail("port calls on Resume")
            }
            advanceTick(600)
            val live = ctl.summaryElapsedMs()
            val now = r.rec.elapsedMs()
            if (live == null || now == null || live != now || live <= frozen!!) fail("elapsed not live: $live vs $now frozen $frozen")
        }
    }

    @Test
    fun endPaths() {
        for (i in 0 until ITERATIONS) EpRun(SEED_BASE + i, i % PATHS).run()
    }
}
