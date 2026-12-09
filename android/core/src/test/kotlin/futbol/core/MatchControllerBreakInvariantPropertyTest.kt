package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerBreakInvariantPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 10: Nothing is recorded outside a Period
//
// A Knockout Match driven by its observed state. In every Break (HALFTIME of any kind,
// FULL_TIME, SHOOTOUT) random allowed or ignored intents run. After each step: Session timer
// running, GPS off, Match Clock and score unchanged, per-Period stats unchanged, no end-of-half
// alert. Re-expressed: the Garmin "only new recorder calls are setSessionFields /
// setKnockoutFields" becomes "no new lifecycle call, and the period and Playing/Sideline time
// facts unchanged" (session and knockout facts may change with the settings).
// **Validates: Requirements 1.8, 2.2, 5.9 (extra-time-and-penalties)**
//
// The three Garmin watchdog splits (seeds 0..33, 34..66, 67..99) are three ranges here too,
// so each range keeps its coverage check and its forced Extra time seed.
class MatchControllerBreakInvariantPropertyTest {
    private companion object {
        const val SEED_BASE = 58000
        const val MAX_PERIODS = 12
    }

    private class BiRun(val seed: Int, val forceEt: Boolean) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        var step = 0
        var sawHt = false
        var sawEtBreak = false
        var sawEtHt = false
        var sawFtReg = false
        var sawFtEt = false
        var sawShootout = false

        var nCalls = 0
        var clock = 0L
        var home: Int? = null
        var away: Int? = null
        var nStats = 0
        var lastPlaying = 0L
        var alerts = 0
        var alertsCtl = 0
        var timeFacts: List<Int>? = null

        init {
            ctl.applyScoreEnabled(rng.next() % 4 != 0)
            ctl.applyKnockout(true)
        }

        fun fail(msg: String): Nothing =
            fail("seed $seed step $step state ${ctl.getState()} period ${ctl.getPeriod()}: $msg")

        private fun timeFacts(): List<Int>? = r.rec.facts?.let {
            listOf(it.period, it.lapPlayingSec, it.lapSidelineSec, it.totalPlayingSec, it.totalSidelineSec)
        }

        fun snap() {
            nCalls = r.rec.calls.size
            clock = ctl.clockMs()
            home = ctl.homeScore()
            away = ctl.awayScore()
            val ps = ctl.periodStats()
            nStats = ps.size
            lastPlaying = if (nStats > 0) ps[nStats - 1].playingMs else 0L
            alerts = r.alr.endOfHalfCount
            alertsCtl = ctl.alertCount()
            timeFacts = timeFacts()
        }

        fun check(what: String) {
            if (!r.rec.started) fail("$what: Session timer stopped")
            if (r.gps.enabled) fail("$what: GPS on")
            if (ctl.clockMs() != clock) fail("$what: clock $clock -> ${ctl.clockMs()}")
            if (ctl.homeScore() != home || ctl.awayScore() != away) fail("$what: score changed")
            if (r.rec.calls.size != nCalls) fail("$what: recorder calls ${r.rec.calls.subList(nCalls, r.rec.calls.size)}")
            if (timeFacts() != timeFacts) fail("$what: time facts $timeFacts -> ${timeFacts()}")
            val ps = ctl.periodStats()
            if (ps.size != nStats) fail("$what: periodStats size $nStats -> ${ps.size}")
            if (nStats > 0 && ps[nStats - 1].playingMs != lastPlaying) fail("$what: last playingMs changed")
            if (r.alr.endOfHalfCount != alerts || ctl.alertCount() != alertsCtl) fail("$what: end-of-half alert")
        }

        fun breakIntent(): String = when (rng.next() % 12) {
            0, 1 -> {
                r.time.advance(1000L * (rng.next() % 900))
                ctl.tick()
                "tick"
            }
            2 -> { ctl.applyHalfLength(1 + rng.next() % 60); "halfLength" }
            3 -> { ctl.applyEtLength(1 + rng.next() % 30); "etLength" }
            4 -> { ctl.applyPosition(rng.next() % 5); "position" }
            5 -> { ctl.applyNumPeriods(1 + rng.next() % 4); "numPeriods" }
            6 -> {
                ctl.applyKnockout(rng.next() % 2 == 0)
                ctl.applyScoreEnabled(rng.next() % 2 == 0)
                ctl.applyClockDown(rng.next() % 2 == 0)
                "toggles"
            }
            7 -> { ctl.setLocked(!ctl.isLocked()); "lock" }
            8 -> { ctl.onKick(rng.next() % 2 == 0, rng.next() % 2 == 0); "kick" }
            9 -> { ctl.onUndoKick(); "undoKick" }
            10 -> { ctl.onGoal(rng.next() % 2 == 0); "goal" }
            else -> if (rng.next() % 2 == 0) {
                ctl.onUndoGoal()
                "undoGoal"
            } else {
                if (ctl.getState() != Id.FULL_TIME) ctl.onExtraTimeChosen() // ignored outside FULL_TIME
                "extraTime"
            }
        }

        fun breakSteps() {
            val st = ctl.getState()
            val steps = 3 + rng.next() % 8
            for (i in 0 until steps) {
                step++
                snap()
                val what = breakIntent()
                if (ctl.getState() != st) fail("$what: state changed to ${ctl.getState()}")
                check(what)
            }
            ctl.setLocked(false)
        }

        fun playSteps() {
            val steps = rng.next() % 5
            for (i in 0 until steps) {
                step++
                val a = rng.next() % 4
                if (a <= 1) {
                    r.time.advance(1000L * (rng.next() % 600))
                    ctl.tick()
                } else if (a == 2) {
                    ctl.onButton()
                } else {
                    ctl.onGoal(rng.next() % 2 == 0)
                }
            }
        }

        fun run() {
            for (k in 0 until MAX_PERIODS * 2) {
                step++
                var st = ctl.getState()
                if (st == Id.PRE_MATCH || st == Id.HALFTIME) {
                    ctl.onButton()
                    if (ctl.getState() != Id.PLAYING) fail("kickoff")
                    playSteps()
                    ctl.applyKnockout(true)
                    ctl.onEndHalfConfirmed()
                    st = ctl.getState()
                    if (st == Id.HALFTIME) {
                        val bk = ctl.breakKind()
                        sawHt = sawHt || bk == Periods.BreakKind.BREAK_HALF_TIME
                        sawEtBreak = sawEtBreak || bk == Periods.BreakKind.BREAK_ET
                        sawEtHt = sawEtHt || bk == Periods.BreakKind.BREAK_ET_HALF_TIME
                    } else if (st != Id.FULL_TIME) {
                        fail("End half with Knockout on")
                    }
                    breakSteps()
                } else if (st == Id.FULL_TIME) {
                    val et = ctl.offersExtraTime()
                    sawFtReg = sawFtReg || et
                    sawFtEt = sawFtEt || !et
                    snap()
                    if (et && (forceEt || rng.next() % 4 != 0)) {
                        ctl.onExtraTimeChosen()
                        if (ctl.getState() != Id.HALFTIME || ctl.breakKind() != Periods.BreakKind.BREAK_ET) {
                            fail("Extra time not accepted")
                        }
                        sawEtBreak = true
                        check("extraTimeChosen")
                        breakSteps()
                    } else {
                        ctl.onPenaltiesChosen()
                        if (ctl.getState() != Id.SHOOTOUT) fail("Penalties not accepted")
                        sawShootout = true
                        check("penaltiesChosen")
                        breakSteps()
                        ctl.onEndShootoutConfirmed()
                        if (ctl.getState() != Id.SUMMARY) fail("End shootout")
                        return
                    }
                } else {
                    fail("unexpected state")
                }
            }
            fail("loop ended without Summary")
        }
    }

    private fun runRange(from: Int, to: Int) {
        val cov = BooleanArray(6)
        for (i in from until to) {
            val r = BiRun(SEED_BASE + i, i == from)
            r.run()
            cov[0] = cov[0] || r.sawHt
            cov[1] = cov[1] || r.sawEtBreak
            cov[2] = cov[2] || r.sawEtHt
            cov[3] = cov[3] || r.sawFtReg
            cov[4] = cov[4] || r.sawFtEt
            cov[5] = cov[5] || r.sawShootout
        }
        assertTrue(cov.all { it }, "seeds $from..$to coverage gap ${cov.toList()}")
    }

    @Test
    fun breakInvariant() {
        runRange(0, 34)
        runRange(34, 67)
        runRange(67, 100)
    }
}
