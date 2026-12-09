package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerLapsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
//
// One iteration drives a Match with Knockout on or off towards a target end path (seed index
// mod 6): Save after FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT or STOPPED, or app exit in
// FULL_TIME or SHOOTOUT, with or without Extra time and 0..2 Resume round trips. At Save / exit
// the facts at lap close are k = Last Played Period entries, periods 1..k, each with the
// stoppage of that Period against its own length; addLap was called k - 1 times; the last
// numPeriods fact is 2. In Summary and SAVE_MENU periodStats() has k records whose playingMs
// sum to totalPlayingMs() and to the time spent in PLAYING; the Session timer is at least that.
// The Shootout adds no lap; Number of Periods changes are rejected after Extra time and in
// FULL_TIME / SHOOTOUT.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose`; `rec.numPeriods`,
// `rec.etLen`, `rec.penHome`, `rec.penAway` are the fields of `rec.facts`.
// **Validates: Requirements 2.2, 7.1, 7.2, 8.1, 8.8, 8.11, 11.8 (extra-time-and-penalties)**
class MatchControllerLapsPropertyTest {
    private companion object {
        const val SEED_BASE = 59000
        const val MAX_STEPS = 80
        const val N = 2
    }

    private class LpRun(val seed: Int, val target: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        val rec = r.rec
        var step = 0
        val halfLen: Int
        val etLen: Int
        val wantResumes: Int
        var ko: Boolean
        var resumes = 0
        val expStop = IntArray(6)
        var endedVia = -1
        var sawEt = false
        var playMs = 0L

        init {
            halfLen = rng.intIn(1, 45)
            etLen = rng.intIn(1, halfLen)
            wantResumes = rng.next() % 3
            ctl.applyHalfLength(halfLen)
            ctl.applyEtLength(etLen)
            ctl.applyScoreEnabled(rng.bool())
            ko = target == 2 || target == 4 || target == 5 || rng.bool()
            ctl.applyKnockout(ko)
        }

        fun fail(msg: String): Nothing =
            fail("seed $seed target $target step $step state ${ctl.getState()} period ${ctl.getPeriod()}: $msg")

        fun stopSec(p: Int, c: Long): Int {
            val len = if (p > N) etLen else halfLen
            val d = c - len * 60000L
            return MatchFacts.secU16(if (d > 0) d else 0)
        }

        fun laps(): List<Pair<Int?, Int?>> = rec.factsAtLapClose.map { it?.period to it?.stoppageSec }

        fun checkStats(what: String) {
            val ps = ctl.periodStats()
            val k = ctl.getPeriod()
            if (ps.size != k) fail("$what: periodStats size ${ps.size} != $k")
            var sum = 0L
            for (i in ps.indices) {
                if (ps[i].period != i + 1) fail("$what: record $i period ${ps[i].period}")
                sum += ps[i].playingMs
            }
            val tot = ctl.totalPlayingMs()
            if (tot == null || tot != sum) fail("$what: totalPlayingMs $tot != sum $sum")
            if (sum != playMs) fail("$what: sum $sum != time in PLAYING $playMs")
            if (rec.timerMs() < sum) fail("$what: timer ${rec.timerMs()} < sum $sum")
        }

        fun checkNumFrozen(what: String) {
            if (ctl.applyNumPeriods(rng.intIn(1, 4))) fail("$what: Number of Periods change accepted")
        }

        fun playSteps() {
            val steps = rng.next() % 5
            for (i in 0 until steps) {
                step++
                val a = rng.next() % 6
                if (a <= 2) {
                    val dt = 1000L * (rng.next() % 900)
                    if (ctl.getState() == Id.PLAYING) playMs += dt
                    r.time.advance(dt)
                    ctl.tick()
                } else if (a == 3) {
                    ctl.onButton()
                } else if (a == 4) {
                    ctl.onGoal(rng.bool())
                } else if (target == 0 || target == 1 || target == 3) {
                    ko = !ko
                    ctl.applyKnockout(ko)
                }
                if (ctl.etPlayed()) checkNumFrozen("play")
            }
        }

        fun breakTicks() {
            val steps = rng.next() % 3
            for (i in 0 until steps) {
                step++
                r.time.advance(1000L * (rng.next() % 900))
                ctl.tick()
            }
        }

        fun finish(save: Boolean, via: Int) {
            val k = ctl.getPeriod()
            if (k < 1 || k > N + 2) fail("bad period at finish")
            expStop[k - 1] = stopSec(k, ctl.clockMs())
            val addLaps = rec.count("addLap")
            if (save) {
                if (!ctl.onSaveChosen()) fail("save failed")
            } else {
                ctl.onAppExit()
            }
            endedVia = via
            if (!rec.saved || ctl.getState() != Id.PRE_MATCH) fail("not saved")
            if (rec.count("addLap") != addLaps || addLaps != k - 1) fail("addLap count ${rec.count("addLap")} for k $k")
            val l = laps()
            if (l.size != k) fail("laps ${l.size} != k $k")
            for (i in 0 until k) {
                if (l[i] != (i + 1) to expStop[i]) fail("lap $i = ${l[i]}, want [${i + 1}, ${expStop[i]}]")
            }
            if (rec.facts?.numPeriods != N) fail("num_periods ${rec.facts?.numPeriods}")
        }

        fun inPeriod() {
            playSteps()
            step++
            if (target == 3 && rng.bool()) {
                if (ctl.getState() == Id.PLAYING) ctl.onButton()
                ctl.onStopTapped()
                if (ctl.getState() != Id.SUMMARY) fail("Stop")
                return
            }
            val p = ctl.getPeriod()
            ctl.onEndHalfConfirmed()
            val st = ctl.getState()
            if (st != Id.HALFTIME && st != Id.FULL_TIME && st != Id.SUMMARY) fail("End half")
            if (ctl.getPeriod() != p || ctl.periodStats().size != p) fail("End half changed period or stats")
            expStop[p - 1] = stopSec(p, ctl.clockMs())
        }

        fun fullTime() {
            checkNumFrozen("fullTime")
            val et = ctl.offersExtraTime()
            if (target == 4 && (!et || rng.bool())) return finish(false, 4)
            if (et && rng.bool()) {
                ctl.onExtraTimeChosen()
                sawEt = true
                if (ctl.getState() != Id.HALFTIME) fail("Extra time")
                return
            }
            if (target == 2 || target == 5 || (target != 0 && rng.bool())) {
                ctl.onPenaltiesChosen()
                if (ctl.getState() != Id.SHOOTOUT) fail("Penalties")
                return
            }
            ctl.onEndMatchConfirmed()
            if (ctl.getState() != Id.SUMMARY) fail("End match")
        }

        fun shootout() {
            val addLaps = rec.count("addLap")
            val nLaps = rec.factsAtLapClose.size
            val kicks = rng.next() % 12
            for (i in 0 until kicks) {
                step++
                if (rng.next() % 5 == 0) ctl.onUndoKick() else ctl.onKick(rng.bool(), rng.bool())
            }
            checkNumFrozen("shootout")
            if (rec.count("addLap") != addLaps || rec.factsAtLapClose.size != nLaps) fail("Shootout added a lap")
            if (target == 5) return finish(false, 5)
            ctl.onEndShootoutConfirmed()
            if (ctl.getState() != Id.SUMMARY) fail("End shootout")
        }

        fun summary() {
            checkStats("summary")
            ctl.onSummaryDone()
            if (ctl.getState() != Id.SAVE_MENU) fail("SAVE_MENU")
            checkStats("saveMenu")
            if (resumes < wantResumes) {
                resumes++
                ctl.onResumeChosen()
                return
            }
            val via = when (ctl.endReason()) {
                EndReason.FINISHED -> 0
                EndReason.ENDED_AT_HALFTIME -> 1
                EndReason.ENDED_AT_SHOOTOUT -> 2
                else -> 3
            }
            finish(true, via)
        }

        fun run() {
            for (i in 0 until MAX_STEPS) {
                step++
                val np = rec.facts?.numPeriods
                if (np != null && np != N) fail("num_periods $np")
                when (val st = ctl.getState()) {
                    Id.PRE_MATCH, Id.HALFTIME -> {
                        if (st == Id.PRE_MATCH && endedVia >= 0) return
                        if (st == Id.HALFTIME) {
                            if (ctl.etPlayed()) checkNumFrozen("halftime")
                            breakTicks()
                            if (target == 1 && rng.bool()) {
                                ctl.onEndMatchConfirmed()
                                continue
                            }
                        }
                        val nl = rec.factsAtLapClose.size
                        val p = ctl.getPeriod()
                        ctl.onButton()
                        if (ctl.getState() != Id.PLAYING || ctl.getPeriod() != p + 1 ||
                            rec.factsAtLapClose.size != (if (p == 0) 0 else nl + 1)
                        ) fail("kickoff")
                        inPeriod()
                    }
                    Id.PLAYING, Id.PAUSED -> inPeriod()
                    Id.FULL_TIME -> fullTime()
                    Id.SHOOTOUT -> shootout()
                    Id.SUMMARY -> summary()
                    else -> fail("unexpected state")
                }
            }
            fail("loop ended without Save or exit")
        }
    }

    private fun runRange(from: Int, to: Int) {
        val cov = BooleanArray(8)
        var runs = 0
        for (i in from until to) {
            val r = LpRun(SEED_BASE + i, i % 6)
            r.run()
            runs++
            if (r.endedVia >= 0) cov[r.endedVia] = true
            cov[6] = cov[6] || r.sawEt
            cov[7] = cov[7] || r.resumes > 0
        }
        assertEquals(to - from, runs)
        for (j in cov.indices) assertTrue(cov[j], "seeds $from..$to coverage gap $j")
    }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    @Test
    fun lapsA() = runRange(0, 50)

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    @Test
    fun lapsB() = runRange(50, 100)

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    // Example: 2 x 45 + 2 x 15 with a 30-Kick Shootout (15 home, 15 away) -> 4 laps [1, 2, 3, 4],
    // ET stoppage against 15 minutes, num_periods 2.
    @Test
    fun lapsExample() {
        val r = ControllerRig()
        val ctl = r.ctl
        val rec = r.rec
        ctl.applyHalfLength(45)
        ctl.applyEtLength(15)
        ctl.applyKnockout(true)
        val ends = longArrayOf(47 * 60000L, 48 * 60000L, 16 * 60000L, 17 * 60000L + 30000L)
        for (p in 0 until 4) {
            ctl.onButton()
            r.time.advance(ends[p])
            ctl.tick()
            ctl.onEndHalfConfirmed()
            if (p == 1) {
                assertEquals(Id.FULL_TIME, ctl.getState(), "no FULL_TIME after 2nd half")
                ctl.onExtraTimeChosen()
            }
            if (p < 3) {
                r.time.advance(5 * 60000L)
                ctl.tick()
            }
        }
        assertEquals(Id.FULL_TIME, ctl.getState(), "no FULL_TIME after 2nd ET half")
        ctl.onPenaltiesChosen()
        for (i in 0 until 15) {
            ctl.onKick(true, i % 3 != 0)
            ctl.onKick(false, i % 2 == 0)
        }
        val sh = ctl.shootout()
        assertTrue(sh != null && sh.kicks(true) == 15 && sh.kicks(false) == 15, "Shootout kicks")
        assertEquals(3, rec.count("addLap"), "addLap before save")
        ctl.onEndShootoutConfirmed()
        assertEquals(4, ctl.periodStats().size)
        ctl.onSummaryDone()
        assertEquals(4, ctl.periodStats().size)
        assertTrue(ctl.onSaveChosen(), "save")
        assertEquals(
            listOf(1 to 120, 2 to 180, 3 to 60, 4 to 150),
            rec.factsAtLapClose.map { it?.period to it?.stoppageSec },
        )
        val f = rec.facts
        assertTrue(
            f != null && f.numPeriods == 2 && f.etLen == 15 && f.penHome == 10 && f.penAway == 8,
            "fields $f",
        )
    }
}
