package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.test.fail
import futbol.core.testfakes.Prng

// Port of garmin/test/MatchControllerSidelinePropertyTest.mc (in-match-focus-loss-hardening
// Properties 1, 2, 3, 4, 8 and 11; task 3.1 and 3.6 unit tests). Same seeds, step counts,
// draw order and splits as the Garmin test.
// Re-expressed on the Kotlin FakeRecorder:
// - Garmin live lap values (`livePeriod`, `liveStopSec`, `liveLapPlaySec`, `liveLapSideSec`,
//   `liveTotalPlaySec`, `liveTotalSideSec`) -> `rec.facts` (period, stoppageSec, lapPlayingSec,
//   lapSidelineSec, totalPlayingSec, totalSidelineSec).
// - `closedLapTimes` and the laps in `deviceLaps` closed by the controller (addLap at the next
//   kickoff, save) -> `factsAtLapClose` (one entry on every addLap() and successful save()).
// - `refreshCount` -> `updateFactsCount` (every fact push, so a superset of Garmin's live
//   refreshes; the "at most one per tick" and "none after Save/Discard" bounds still hold).
// - `closedLaps` -> `factsAtLapClose`.
// Garmin-only, omitted (parity.md, task 4.14): the device auto-lap / firmware lap close
// (`externalLapClose`, `deviceAutoLapHasPeriod`, the extLap steps of Property 4) and the FIT
// field table checks of `timeFieldsAndLiveValues` (`FitSchema.FIELD_COUNT`, `inSpec` 10..13).
// The Kotlin core has no ActivityRecording device-lap mechanism and no FIT ids.
// **Validates: Requirements 1.1, 2.1, 13.1**
class MatchControllerSidelinePropertyTest {
    private companion object {
        const val SEED_BASE = 61000
        const val TRACE_STEPS = 80
        const val P2_SEED_BASE = 65000
        const val P3_SEED_BASE = 66000
        const val P11_SEED_BASE = 67000
        const val P4_SEED_BASE = 68000
        const val P8_SEED_BASE = 69000
        const val SL_STEPS = 80
    }

    private class Fail(msg: String) : Exception(msg)

    private fun ControllerRig.ticks(n: Int) {
        repeat(n) {
            time.advance(1000)
            ctl.tick()
        }
    }

    /** Live facts as the Garmin live tuple (period, stop, lapPlay, lapSide, totPlay, totSide). */
    private fun live(f: MatchFacts?): List<Int?> = if (f == null) listOf(null, null, null, null, null, null)
    else listOf(f.period, f.stoppageSec, f.lapPlayingSec, f.lapSidelineSec, f.totalPlayingSec, f.totalSidelineSec)

    private fun checkLive(r: ControllerRig, exp: List<Int>, what: String) {
        assertEquals(exp, live(r.rec.facts), "$what: live facts")
    }

    // ---- Concrete cases ------------------------------------------------------

    // Property 1, case 1: the timer keeps running on the Sideline.
    @Test
    fun timerRunsOnSideline() {
        val r = ControllerRig()
        r.ctl.onButton() // kickoff
        r.ctl.onButton() // Sideline
        r.ticks(600)
        assertTrue(r.rec.started, "Sideline 600 s: rec.started false, calls ${r.rec.calls} timerMs ${r.rec.timerMs()}")
    }

    // Property 1, case 2: the timer keeps running in Halftime.
    @Test
    fun timerRunsInHalftime() {
        val r = ControllerRig()
        r.ctl.onButton()
        r.ctl.onEndHalfConfirmed()
        assertEquals(Id.HALFTIME, r.ctl.getState(), "state after End half")
        r.ticks(900)
        assertTrue(
            r.rec.started && r.rec.count("stop") == 0,
            "Halftime 900 s: rec.started ${r.rec.started} stops ${r.rec.count("stop")} calls ${r.rec.calls}",
        )
    }

    // Property 2, case 3: one Sideline buzz at the switch.
    @Test
    fun sidelineCueAtSwitch() {
        val r = ControllerRig()
        r.ctl.onButton()
        r.ctl.onButton()
        assertTrue(
            r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 0,
            "after the switch: sidelineOnCount ${r.alr.sidelineOnCount} sidelineOffCount ${r.alr.sidelineOffCount}",
        )
    }

    // Property 4, case 4: the session-end lap carries its Period. Garmin checked the H-latch
    // `deviceLaps`; here the lap closed by save on app exit is `factsAtLapClose`.
    @Test
    fun sessionEndLapHasPeriod() {
        val r = ControllerRig()
        r.ctl.onButton()
        r.ticks(600)
        r.ctl.onButton() // Sideline
        r.ticks(60)
        r.ctl.onAppExit()
        val laps = r.rec.factsAtLapClose
        assertTrue(laps.size == 1 && laps[0]?.period == 1, "onAppExit from the Sideline: factsAtLapClose $laps")
    }

    // Property 4, case 5 (Garmin `deviceAutoLapHasPeriod`): omitted, Garmin-only. It closes a
    // lap through the fake's `externalLapClose()` (a Run auto-lap by the device firmware);
    // the Kotlin core has no device-lap mechanism.

    // Property 3, case 6: the live lap values are set after a tick. The Garmin FIT field table
    // part (`FitSchema.FIELD_COUNT == 14`, `inSpec(10..13)`) is Garmin-only and omitted.
    @Test
    fun timeFieldsAndLiveValues() {
        val r = ControllerRig()
        r.ctl.onButton()
        val n = r.rec.updateFactsCount
        r.ticks(1)
        assertNotNull(r.rec.facts, "after kickoff + 1 tick: facts null, updateFactsCount ${r.rec.updateFactsCount}")
        assertTrue(r.rec.updateFactsCount > n, "tick pushed no live facts")
    }

    // Task 3.1 unit test (Property 11 read model).
    @Test
    fun sidelineTimePerPeriodAndTotal() {
        val r = ControllerRig()
        val c = r.ctl
        c.onButton()
        r.ticks(10)
        c.onButton() // Sideline
        r.ticks(30)
        c.onEndHalfConfirmed() // from the Sideline -> Halftime
        r.ticks(120)
        assertEquals(Id.HALFTIME, c.getState(), "state after End half")
        var st = c.periodStats()
        assertTrue(
            st.size == 1 && st[0].sidelineMs == 30000L && st[0].playingMs == 10000L,
            "Halftime: periodStats $st",
        )
        c.onButton() // next kickoff
        r.ticks(20)
        c.onButton() // Sideline
        r.ticks(45)
        c.onButton() // On pitch
        r.ticks(5)
        st = c.periodStats()
        assertTrue(st.size == 2 && st[0].sidelineMs == 30000L && st[1].sidelineMs == 45000L, "Period 2: periodStats $st")
        assertEquals(45000L, c.periodSidelineMs(), "periodSidelineMs")
        assertEquals(75000L, c.totalSidelineMs(), "totalSidelineMs")
        assertTrue(
            c.periodPlayingMs() == 25000L && c.totalPlayingMs() == 35000L,
            "periodPlayingMs ${c.periodPlayingMs()} totalPlayingMs ${c.totalPlayingMs()}",
        )
    }

    // ---- Live refresh unit tests (task 3.6) ----------------------------------

    // Property 4: kickoff, stoppage, Halftime freeze, next kickoff and the closed lap times.
    @Test
    fun liveValuesAcrossPeriods() {
        val r = ControllerRig()
        val c = r.ctl
        c.applyHalfLength(1)
        c.onButton()
        checkLive(r, listOf(1, 0, 0, 0, 0, 0), "after kickoff")
        r.ticks(50)
        c.onButton() // Sideline
        r.ticks(10)
        c.onButton() // On pitch
        r.ticks(20) // clock 80 s: 20 s of stoppage
        checkLive(r, listOf(1, 20, 70, 10, 70, 10), "in stoppage")
        c.onEndHalfConfirmed()
        r.ticks(120)
        checkLive(r, listOf(1, 20, 70, 10, 70, 10), "Halftime")
        c.onButton() // next kickoff
        checkLive(r, listOf(2, 0, 0, 0, 70, 10), "after the next kickoff")
        val lt = r.rec.factsAtLapClose
        assertTrue(
            lt.size == 1 && lt[0]?.lapPlayingSec == 70 && lt[0]?.lapSidelineSec == 10,
            "factsAtLapClose at addLap $lt",
        )
        r.ticks(30)
        c.onButton() // Sideline
        r.ticks(5)
        checkLive(r, listOf(2, 0, 30, 5, 100, 15), "Period 2")
    }

    // Property 4: Summary entry sets the final values while the timer runs; Save closes the lap
    // with them; no fact push after Save.
    @Test
    fun liveValuesAtSummaryAndSave() {
        val r = ControllerRig()
        val c = r.ctl
        c.onButton()
        r.ticks(100)
        c.onButton() // Sideline
        r.ticks(20)
        c.onStopTapped() // Summary(STOPPED)
        checkLive(r, listOf(1, 0, 100, 20, 100, 20), "Summary entry")
        r.ticks(30)
        checkLive(r, listOf(1, 0, 100, 20, 100, 20), "Summary + 30 s")
        c.onSummaryDone()
        assertTrue(c.onSaveChosen(), "save failed")
        // Garmin deviceLaps (period, -, play, side) and closedLapTimes (play, side) at save.
        val lt = r.rec.factsAtLapClose
        assertTrue(
            lt.size == 1 && lt[0]?.period == 1 && lt[0]?.lapPlayingSec == 100 && lt[0]?.lapSidelineSec == 20,
            "factsAtLapClose at save $lt",
        )
        val n = r.rec.updateFactsCount
        r.ticks(10)
        assertEquals(n, r.rec.updateFactsCount, "updateFactsCount after Save")
    }

    // Property 4: no fact push after Discard.
    @Test
    fun noLiveRefreshAfterDiscard() {
        val r = ControllerRig()
        val c = r.ctl
        c.onButton()
        r.ticks(10)
        c.onButton()
        c.onStopTapped()
        c.onSummaryDone()
        assertTrue(c.onDiscardConfirmed(), "discard failed")
        val n = r.rec.updateFactsCount
        r.ticks(10)
        assertEquals(n, r.rec.updateFactsCount, "updateFactsCount after Discard")
    }

    // ---- Scoped property (C_timer) ------------------------------------------

    private class TimerTrace(val seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        var step = 0
        val ko: Boolean = rng.bool()

        init {
            r.ctl.applyKnockout(ko)
            r.ctl.applyScoreEnabled(rng.bool())
            r.ctl.applyHalfLength(rng.intIn(1, 10))
        }

        fun fail(msg: String): Nothing = throw Fail(
            "seed $seed step $step ko $ko state ${r.ctl.getState()} period ${r.ctl.getPeriod()}: $msg calls ${r.rec.calls}",
        )

        fun advance() {
            r.time.advance(1000L * rng.intIn(1, 180))
            r.ctl.tick()
        }

        fun act() {
            val c = r.ctl
            val a = rng.intIn(0, 9)
            when (c.getState()) {
                Id.PLAYING -> when {
                    a <= 3 -> advance()
                    a <= 6 -> c.onButton()
                    a == 7 -> c.onGoal(rng.bool())
                    else -> c.onEndHalfConfirmed()
                }
                Id.PAUSED -> when {
                    a <= 3 -> advance()
                    a <= 5 -> c.onButton()
                    a == 6 -> c.onResumeTapped()
                    a <= 8 -> c.onEndHalfConfirmed()
                    rng.intIn(0, 3) == 0 -> c.onStopTapped()
                    else -> advance()
                }
                Id.HALFTIME -> when {
                    a <= 4 -> advance()
                    a <= 8 -> c.onButton()
                    else -> c.onEndMatchConfirmed()
                }
                Id.FULL_TIME -> when {
                    a <= 2 -> advance()
                    a <= 5 -> c.onExtraTimeChosen()
                    a <= 8 -> c.onPenaltiesChosen()
                    else -> c.onFullTimeEndMatch()
                }
                Id.SHOOTOUT -> when {
                    a <= 1 -> advance()
                    a <= 8 -> c.onKick(rng.bool(), rng.bool())
                    else -> c.onEndShootoutConfirmed()
                }
                else -> advance()
            }
        }

        fun run() {
            r.ctl.onButton()
            if (r.ctl.getState() != Id.PLAYING) fail("kickoff failed")
            step = 1
            while (step <= TRACE_STEPS) {
                act()
                if (r.ctl.getState() == Id.SUMMARY) return
                if (!r.rec.started) fail("Session timer stopped before Summary")
                if (r.rec.count("start") != 1 || r.rec.count("stop") != 0) {
                    fail("start ${r.rec.count("start")} stop ${r.rec.count("stop")} before Summary")
                }
                step++
            }
        }
    }

    private fun runRange(what: String, from: Int, to: Int, maxFailures: Int = Int.MAX_VALUE, one: (Int) -> Unit) {
        val msgs = mutableListOf<String>()
        var failed = 0
        for (i in from until to) {
            try {
                one(i)
            } catch (e: Fail) {
                failed++
                if (msgs.size < 3) msgs.add(e.message ?: "")
                if (failed >= maxFailures) break
            }
        }
        if (failed > 0) fail("$what: $failed failing traces\n" + msgs.joinToString("\n"))
    }

    private fun runTimerRange(from: Int, to: Int) =
        runRange("seeds ${SEED_BASE + from}..${SEED_BASE + to - 1}", from, to) { TimerTrace(SEED_BASE + it).run() }

    // Property 1: Session timer runs for the whole Match.
    @Test fun timerRunsUntilSummaryA() = runTimerRange(0, 25)
    @Test fun timerRunsUntilSummaryB() = runTimerRange(25, 50)
    @Test fun timerRunsUntilSummaryC() = runTimerRange(50, 75)
    @Test fun timerRunsUntilSummaryD() = runTimerRange(75, 100)

    // ---- Properties 2, 3, 4 and 11 -------------------------------------------

    // One random trace from kickoff through Sideline switches, ticks, goals, End half, next
    // kickoff, Extra time, Penalties, kicks, every Summary entry, Resume from the Save menu and
    // Save or Discard, with random out-of-state intents and lock toggles. Model: a sideline
    // stopwatch per Period (tick advances spent in PAUSED). prop selects the property checked.
    private class SlTrace(val seed: Int, val prop: Int) {
        val rng = Prng(seed)
        val r = ControllerRig()
        var step = 0
        var action = ""
        var actArg = 0L
        val side = longArrayOf(0, 0, 0, 0) // model PAUSED ms per Period (index k - 1)
        var expOn = 0
        var expOff = 0
        var expLap: List<Int>? = null // [play s, side s] expected for a lap closed by this step
        var lapsBefore = 0
        var breakSide: Long? = null
        var summarySide: Long? = null
        var prevPeriod = 0

        init {
            r.ctl.applyKnockout(rng.bool())
            r.ctl.applyScoreEnabled(rng.bool())
            r.ctl.applyHalfLength(rng.intIn(1, 10))
            r.ctl.applyNumPeriods(rng.intIn(1, 2))
        }

        fun fail(msg: String): Nothing = throw Fail(
            "Property $prop seed $seed step $step action $action $actArg state ${r.ctl.getState()} " +
                "period ${r.ctl.getPeriod()}: $msg model side ${side.toList()}",
        )

        fun inSession() = r.ctl.getState() != Id.PRE_MATCH

        fun isBreak(s: Id) = s == Id.HALFTIME || s == Id.FULL_TIME || s == Id.SHOOTOUT

        fun advance() {
            val dt = 1000L * rng.intIn(1, 180)
            if (r.ctl.getState() == Id.PAUSED) {
                val p = r.ctl.getPeriod()
                side[p - 1] += dt
            }
            action = "tick"
            actArg = dt
            r.time.advance(dt)
            r.ctl.tick()
        }

        fun button() {
            val s = r.ctl.getState()
            if (s == Id.PLAYING) expOn++ else if (s == Id.PAUSED) expOff++
            action = "button"
            r.ctl.onButton()
        }

        fun resumeTap() {
            if (r.ctl.getState() == Id.PAUSED && !r.ctl.isLocked()) expOff++
            action = "resumeTap"
            r.ctl.onResumeTapped()
        }

        fun noise() {
            val c = r.ctl
            val a = rng.intIn(0, 13)
            action = "noise"
            actArg = a.toLong()
            when (a) {
                0 -> resumeTap()
                1 -> c.onStopTapped()
                2 -> c.onEndHalfConfirmed()
                3 -> c.onGoal(rng.bool())
                4 -> c.onUndoGoal()
                5 -> c.onKick(rng.bool(), rng.bool())
                6 -> c.onUndoKick()
                7 -> c.onExtraTimeChosen()
                8 -> c.onPenaltiesChosen()
                9 -> c.onEndMatchConfirmed()
                10 -> c.onSummaryDone()
                11 -> c.setLocked(rng.bool())
                12 -> c.onResumeChosen()
                else -> button()
            }
        }

        fun act() {
            val c = r.ctl
            if (rng.intIn(0, 9) == 0) {
                noise()
                return
            }
            val a = rng.intIn(0, 9)
            when (c.getState()) {
                Id.PLAYING -> when {
                    a <= 3 -> advance()
                    a <= 6 -> button()
                    a == 7 -> { action = "goal"; c.onGoal(rng.bool()) }
                    else -> { action = "endHalf"; c.onEndHalfConfirmed() }
                }
                Id.PAUSED -> when {
                    a <= 3 || a == 9 -> advance()
                    a <= 5 -> button()
                    a == 6 -> resumeTap()
                    a == 7 -> { action = "endHalf"; c.onEndHalfConfirmed() }
                    else -> { action = "stop"; c.onStopTapped() }
                }
                Id.HALFTIME -> when {
                    a <= 4 -> advance()
                    a <= 8 -> button()
                    else -> { action = "endMatch"; c.onEndMatchConfirmed() }
                }
                Id.FULL_TIME -> when {
                    a <= 2 -> advance()
                    a <= 5 -> { action = "extraTime"; c.onExtraTimeChosen() }
                    a <= 8 -> { action = "penalties"; c.onPenaltiesChosen() }
                    else -> { action = "fullTimeEnd"; c.onFullTimeEndMatch() }
                }
                Id.SHOOTOUT -> when {
                    a <= 1 -> advance()
                    a <= 8 -> { action = "kick"; c.onKick(rng.bool(), rng.bool()) }
                    else -> { action = "endShootout"; c.onEndShootoutConfirmed() }
                }
                Id.SUMMARY -> when {
                    a <= 3 -> advance()
                    a <= 6 -> { action = "summaryDone"; c.onSummaryDone() }
                    else -> button()
                }
                Id.SAVE_MENU -> when {
                    a <= 5 -> { action = "resume"; c.onResumeChosen() }
                    a == 6 -> advance()
                    a <= 8 -> { action = "save"; c.onSaveChosen() }
                    else -> { action = "discard"; c.onDiscardConfirmed() }
                }
                else -> advance()
            }
        }

        // In a Break or the Save menu the next lap close (next kickoff, Save) must carry the
        // last record's times.
        fun beforeStep() {
            lapsBefore = r.rec.factsAtLapClose.size
            prevPeriod = r.ctl.getPeriod()
            expLap = null
            val s = r.ctl.getState()
            if (s == Id.HALFTIME || s == Id.SAVE_MENU) {
                val st = r.ctl.periodStats()
                if (st.isNotEmpty()) {
                    val last = st[st.size - 1]
                    expLap = listOf(MatchFacts.secU16(last.playingMs), MatchFacts.secU16(last.sidelineMs))
                }
            }
        }

        fun checkPeriods() {
            val st = r.ctl.periodStats()
            val n = r.ctl.getPeriod()
            if (n < 1 || n > 4 || st.size != n) fail("periodStats size ${st.size} for period $n")
            for (k in 0 until n) {
                if (st[k].sidelineMs != side[k]) fail("periodStats()[$k].sidelineMs ${st[k].sidelineMs}, model ${side[k]}")
            }
        }

        fun modelTotal(): Long = side.sum()

        fun check2() {
            if (r.alr.sidelineOnCount != expOn || r.alr.sidelineOffCount != expOff) {
                fail("sidelineOnCount ${r.alr.sidelineOnCount} sidelineOffCount ${r.alr.sidelineOffCount}, model $expOn / $expOff")
            }
        }

        // Property 3: per-Period sidelineMs, live time facts and closed lap times.
        fun check3() {
            val lt = r.rec.factsAtLapClose
            if (lt.size != lapsBefore) {
                val e = expLap
                if (e == null || lt.size != lapsBefore + 1) fail("factsAtLapClose $lapsBefore -> ${lt.size} entries, expected $expLap")
                val got = lt[lt.size - 1]
                if (got == null || got.lapPlayingSec != e[0] || got.lapSidelineSec != e[1]) fail("factsAtLapClose last $got, expected $e")
            }
            if (!inSession()) return
            checkPeriods()
            val c = r.ctl
            val f = r.rec.facts
            val tp = c.totalPlayingMs()
            val ts = c.totalSidelineMs()
            if (tp == null || ts == null) fail("totals null in a Session")
            if (c.periodSidelineMs() != side[c.getPeriod() - 1]) fail("periodSidelineMs ${c.periodSidelineMs()}")
            if (f == null ||
                f.lapPlayingSec != MatchFacts.secU16(c.periodPlayingMs()) ||
                f.lapSidelineSec != MatchFacts.secU16(c.periodSidelineMs()) ||
                f.totalPlayingSec != MatchFacts.secU16(tp) ||
                f.totalSidelineSec != MatchFacts.secU16(ts)
            ) {
                fail("live $f, read model play ${c.periodPlayingMs()} side ${c.periodSidelineMs()} totals $tp / $ts")
            }
        }

        // Property 11: totals, Break freeze, Summary freeze and continuation.
        fun check11(prev: Id) {
            if (!inSession()) return
            checkPeriods()
            val c = r.ctl
            val ts = c.totalSidelineMs()
            val st = c.periodStats()
            val sum = st.sumOf { it.sidelineMs }
            val mt = modelTotal()
            if (ts == null || ts != sum || ts != mt) fail("totalSidelineMs $ts, sum of Periods $sum, model $mt")
            val s = c.getState()
            if (isBreak(s)) {
                val last = st[st.size - 1].sidelineMs
                if (last != side[c.getPeriod() - 1]) fail("Break: last record sidelineMs $last, model ${side[c.getPeriod() - 1]}")
                val b = breakSide
                if (b == null) breakSide = last else if (last != b) fail("Break: sidelineMs changed $b -> $last")
            } else {
                breakSide = null
            }
            val inSummary = s == Id.SUMMARY || s == Id.SAVE_MENU
            val fz = summarySide
            if (inSummary) {
                if (fz == null) summarySide = ts else if (ts != fz) fail("Summary: totalSidelineMs changed $fz -> $ts")
            } else {
                if (fz != null && (prev == Id.SUMMARY || prev == Id.SAVE_MENU) && ts != fz) {
                    fail("Resume: totalSidelineMs $ts, frozen value $fz")
                }
                summarySide = null
            }
        }

        // Property 4: every lap the controller closed in this step (addLap at the next kickoff,
        // save) carries the Period before the step (Garmin checked `deviceLaps`, which also held
        // the Garmin-only device lap closes). In a Session the live lap facts equal the read model.
        fun check4() {
            val lt = r.rec.factsAtLapClose
            for (i in lapsBefore until lt.size) {
                val p = lt[i]?.period
                if (p == null || p != prevPeriod) fail("factsAtLapClose[$i] ${lt[i]}, expected period $prevPeriod")
            }
            if (!inSession()) return
            val c = r.ctl
            val f = r.rec.facts
            if (f == null ||
                f.period != c.getPeriod() ||
                f.stoppageSec != MatchFacts.secU16(c.stoppageMs()) ||
                f.lapPlayingSec != MatchFacts.secU16(c.periodPlayingMs()) ||
                f.lapSidelineSec != MatchFacts.secU16(c.periodSidelineMs())
            ) {
                fail(
                    "live $f, read model period ${c.getPeriod()} stoppageMs ${c.stoppageMs()} " +
                        "play ${c.periodPlayingMs()} side ${c.periodSidelineMs()}",
                )
            }
        }

        fun check(prev: Id) = when (prop) {
            2 -> check2()
            3 -> check3()
            4 -> check4()
            else -> check11(prev)
        }

        // Property 4 steps: Garmin closes a device lap (`externalLapClose`, Run auto-lap or
        // firmware save) in about one step in six. That device lap is Garmin-only; the draw is
        // kept so the traces match the Garmin test, and the step does nothing to the controller
        // (as on Garmin, where only the fake recorder changed).
        fun doStep() {
            if (prop == 4 && rng.intIn(0, 5) == 0) {
                action = "extLap (Garmin-only, no-op)"
                return
            }
            act()
        }

        fun run() {
            button() // kickoff
            if (r.ctl.getState() != Id.PLAYING) fail("kickoff failed")
            check(Id.PRE_MATCH)
            step = 1
            while (step <= SL_STEPS) {
                val prev = r.ctl.getState()
                beforeStep()
                doStep()
                check(prev)
                if (!inSession()) return // saved or discarded
                step++
            }
        }
    }

    private fun runSlRange(prop: Int, base: Int, from: Int, to: Int) =
        runRange("Property $prop seeds ${base + from}..${base + to - 1}", from, to) { SlTrace(base + it, prop).run() }

    // Property 2: Sideline switch cue.
    @Test fun sidelineCueCountsA() = runSlRange(2, P2_SEED_BASE, 0, 25)
    @Test fun sidelineCueCountsB() = runSlRange(2, P2_SEED_BASE, 25, 50)
    @Test fun sidelineCueCountsC() = runSlRange(2, P2_SEED_BASE, 50, 75)
    @Test fun sidelineCueCountsD() = runSlRange(2, P2_SEED_BASE, 75, 100)

    // Property 3: Sideline time and the time facts.
    @Test fun sidelineTimeFieldsA() = runSlRange(3, P3_SEED_BASE, 0, 25)
    @Test fun sidelineTimeFieldsB() = runSlRange(3, P3_SEED_BASE, 25, 50)
    @Test fun sidelineTimeFieldsC() = runSlRange(3, P3_SEED_BASE, 50, 75)
    @Test fun sidelineTimeFieldsD() = runSlRange(3, P3_SEED_BASE, 75, 100)

    // Property 11: Sideline time shown equals the sideline stopwatch.
    @Test fun sidelineShownA() = runSlRange(11, P11_SEED_BASE, 0, 25)
    @Test fun sidelineShownB() = runSlRange(11, P11_SEED_BASE, 25, 50)
    @Test fun sidelineShownC() = runSlRange(11, P11_SEED_BASE, 50, 75)
    @Test fun sidelineShownD() = runSlRange(11, P11_SEED_BASE, 75, 100)

    // Property 4: Lap values current while the timer runs.
    @Test fun liveLapValuesA() = runSlRange(4, P4_SEED_BASE, 0, 25)
    @Test fun liveLapValuesB() = runSlRange(4, P4_SEED_BASE, 25, 50)
    @Test fun liveLapValuesC() = runSlRange(4, P4_SEED_BASE, 50, 75)
    @Test fun liveLapValuesD() = runSlRange(4, P4_SEED_BASE, 75, 100)

    // ---- Property 8: bounded work per tick -----------------------------------

    // One long Match played to Save; every tick does at most one metrics read, one fact push
    // (Garmin: live refresh) and one vibration; structures stay bounded by Periods, goals, kicks.
    private class BoundTrace(val seed: Int) {
        val maxSteps = 600
        val rng = Prng(seed)
        val r = ControllerRig()
        var step = 0
        var ticks = 0
        var kickoffAt = 0L
        var stopTarget = 0L
        var breakTicks = 0
        var goalCalls = 0
        var kickTries = 0
        val budgetMs: Long
        val kickTarget: Int

        init {
            r.ctl.applyKnockout(rng.intIn(0, 3) != 0)
            r.ctl.applyScoreEnabled(rng.intIn(0, 3) != 0)
            r.ctl.applyHalfLength(rng.intIn(1, 45))
            r.ctl.applyNumPeriods(rng.intIn(1, 2))
            r.ctl.applyEtLength(rng.intIn(1, 15))
            budgetMs = 60000L * rng.intIn(10, 120)
            kickTarget = rng.intIn(0, 70)
        }

        fun fail(msg: String): Nothing = throw Fail(
            "Property 8 seed $seed step $step tick $ticks state ${r.ctl.getState()} period ${r.ctl.getPeriod()}: $msg",
        )

        fun vibrations(): Int {
            val a = r.alr
            return a.endOfHalfCount + a.goalTickCount + a.shootoutDecidedCount + a.sidelineOnCount + a.sidelineOffCount
        }

        fun tick() {
            val reads = r.met.readCount
            val pushes = r.rec.updateFactsCount
            val vib = vibrations()
            r.time.advance(1000L * rng.intIn(1, 120))
            r.ctl.tick()
            ticks++
            val dr = r.met.readCount - reads
            val df = r.rec.updateFactsCount - pushes
            val dv = vibrations() - vib
            if (dr > 1 || df > 1 || dv > 1) fail("one tick: $dr metrics reads, $df fact pushes, $dv vibrations")
        }

        fun over() = r.time.nowMs() - kickoffAt >= budgetMs

        fun inPeriod() {
            val c = r.ctl
            if (over() || c.clockMs() >= c.periodLengthMs() + stopTarget) {
                c.onEndHalfConfirmed()
                stopTarget = 60000L * rng.intIn(0, 5)
                breakTicks = rng.intIn(0, 3)
                return
            }
            val a = rng.intIn(0, 9)
            when {
                a <= 6 -> tick()
                a == 7 -> c.onButton()
                a == 8 -> {
                    goalCalls++
                    c.onGoal(rng.bool())
                }
                else -> c.onUndoGoal()
            }
        }

        fun act() {
            val c = r.ctl
            when (c.getState()) {
                Id.PLAYING, Id.PAUSED -> inPeriod()
                Id.HALFTIME -> when {
                    over() -> c.onEndMatchConfirmed()
                    breakTicks > 0 -> {
                        breakTicks--
                        tick()
                    }
                    else -> c.onButton() // next kickoff
                }
                Id.FULL_TIME -> {
                    if (!over() && rng.bool()) {
                        c.onExtraTimeChosen()
                        breakTicks = rng.intIn(0, 3)
                    }
                    if (c.getState() == Id.FULL_TIME) c.onPenaltiesChosen()
                    if (c.getState() == Id.FULL_TIME) c.onFullTimeEndMatch()
                }
                Id.SHOOTOUT -> {
                    if (kickTries >= kickTarget) {
                        c.onEndShootoutConfirmed()
                    } else if (rng.intIn(0, 4) == 0) {
                        tick()
                    } else {
                        c.onKick(kickTries % 2 == 0, rng.bool())
                        kickTries++
                    }
                }
                Id.SUMMARY -> {
                    tick()
                    c.onSummaryDone()
                }
                Id.SAVE_MENU -> c.onSaveChosen()
                else -> tick()
            }
        }

        fun checkBounds() {
            val c = r.ctl
            val n = c.getPeriod()
            val maxP = c.numPeriods() + 2
            if (n > maxP) fail("period $n above $maxP")
            val laps = r.rec.factsAtLapClose.size
            if (laps > n && c.getState() != Id.PRE_MATCH) fail("factsAtLapClose $laps for period $n")
            if (c.getState() == Id.PRE_MATCH) return
            val st = c.periodStats()
            if (st.size > n) fail("periodStats size ${st.size} for period $n")
            val sc = c.score()
            if (sc != null && sc.home() + sc.away() > goalCalls) fail("score ${sc.home()}-${sc.away()} above $goalCalls goals")
            val sh = c.shootout()
            if (sh != null && (sh.size() > kickTries || sh.size() > 2 * Shootout.MAX_KICKS)) {
                fail("shootout size ${sh.size()} after $kickTries kicks")
            }
        }

        fun run() {
            kickoffAt = r.time.nowMs()
            r.ctl.onButton()
            if (r.ctl.getState() != Id.PLAYING) fail("kickoff failed")
            stopTarget = 60000L * rng.intIn(0, 5)
            step = 1
            while (step <= maxSteps) {
                act()
                checkBounds()
                if (r.ctl.getState() == Id.PRE_MATCH) return // saved
                step++
            }
            fail("no Save after $maxSteps steps")
        }
    }

    // Garmin stops a range after 3 failures (the first counterexamples are logged).
    private fun runBoundRange(from: Int, to: Int) =
        runRange("Property 8 seeds ${P8_SEED_BASE + from}..${P8_SEED_BASE + to - 1}", from, to, maxFailures = 3) {
            BoundTrace(P8_SEED_BASE + it).run()
        }

    @Test fun boundedWorkA() = runBoundRange(0, 10)
    @Test fun boundedWorkB() = runBoundRange(10, 20)
    @Test fun boundedWorkC() = runBoundRange(20, 30)
    @Test fun boundedWorkD() = runBoundRange(30, 40)
    @Test fun boundedWorkE() = runBoundRange(40, 50)
    @Test fun boundedWorkF() = runBoundRange(50, 60)
    @Test fun boundedWorkG() = runBoundRange(60, 70)
    @Test fun boundedWorkH() = runBoundRange(70, 80)
    @Test fun boundedWorkI() = runBoundRange(80, 90)
    @Test fun boundedWorkJ() = runBoundRange(90, 100)
}
