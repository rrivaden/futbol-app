package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.FakeTime
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerPlayingTimeEquivalencePropertyTest.mc.
// in-match-focus-loss-hardening task 2, Properties 9 and 10 (Preservation: Playing Time equal
// to today's; existing match behaviour). The expected Playing Time comes from a test-only
// LegacyTimer stopwatch on the shared FakeTime, started and stopped by the test at the legacy
// Session timer's start() / stop() points (chosen by the intent and the model state, never by
// reading rec.calls), with per-Period baselines:
//   Playing Time = min(clock, timer(now) - timer(beginPeriod)).
// Each trace drives a MatchController through random intents and after every step checks the
// state, Period, Match Clock, lock, periodPlayingMs(), totalPlayingMs(), every periodStats()
// entry (Playing Time, HR, speed and, in the distance variant, d(end) - d(begin)), the closed
// laps and the alert counts against an independent reference model.
// Same seeds (63000 + 0..199), draw order, 50 steps per trace and 20 traces per test as the
// Garmin test; a failure message names seed and step.
// Re-expressed: `rec.closedLaps` [period, stoppageSec] is `factsAtLapClose` (period,
// stoppageSec); `FitSchema.stoppageSec` is `MatchFacts.secU16`.
class MatchControllerPlayingTimeEquivalencePropertyTest {
    private class Fail(msg: String) : Exception(msg)

    /** Stopwatch on the shared FakeTime; start() and stop() are idempotent (as MatchClock). */
    private class LegacyTimer(private val time: FakeTime) {
        var running = false
        private var accMs = 0L
        private var fromMs = 0L
        fun start() {
            if (!running) {
                fromMs = time.nowMs()
                running = true
            }
        }
        fun stop() {
            if (running) {
                accMs += time.nowMs() - fromMs
                running = false
            }
        }
        fun reset() {
            accMs = 0L
            running = false
        }
        fun valueMs(): Long = if (running) accMs + (time.nowMs() - fromMs) else accMs
    }

    /** One Period of the reference model. */
    private class LegacyPeriod(val period: Int, val baseTimerMs: Long, val beginDist: Double?) {
        var open = true
        var endTimerMs = 0L
        var endClockMs = 0L
        var endDist: Double? = null
        var hrSum = 0
        var hrCount = 0
        var maxHr: Int? = null
        var maxSpeed: Double? = null
    }

    private class EqTrace(val seed: Int, val distVariant: Boolean) {
        val r = ControllerRig()
        val time = r.time
        val rec = r.rec
        val met = r.met
        val alr = r.alr
        val ctl = r.ctl
        val rng = Prng(seed)
        var step = 0

        // Reference model.
        var state = Id.PRE_MATCH
        var period = 0
        val numPeriods: Int
        var halfLen: Int
        var etLen: Int
        var ko: Boolean
        var scoreSetting: Boolean
        var scoreOn = false
        var locked = false
        var endReason: EndReason? = null
        var alertFired = false
        val timer = LegacyTimer(time) // today's Session timer
        val clock = LegacyTimer(time) // Match Clock
        var recs = mutableListOf<LegacyPeriod>()
        var kicks = mutableListOf<Boolean>() // home flag per Kick
        val expLaps = mutableListOf<Pair<Int?, Int?>>()
        var expEndOfHalf = 0
        var expGoalTick = 0
        var expDecided = 0

        init {
            numPeriods = rng.intIn(1, 2)
            ctl.applyNumPeriods(numPeriods)
            halfLen = rng.intIn(1, 10)
            ctl.applyHalfLength(halfLen)
            etLen = rng.intIn(1, if (halfLen < 8) halfLen else 8) // ET Length is 1..Half Length
            ctl.applyEtLength(etLen)
            ko = rng.bool()
            ctl.applyKnockout(ko)
            scoreSetting = rng.bool()
            ctl.applyScoreEnabled(scoreSetting)
            // Distance variant: always a distance; otherwise sometimes none.
            met.distanceM = if (!distVariant && rng.intIn(0, 3) == 0) null else 0.0
        }

        fun fail(msg: String): Nothing = throw Fail(
            "seed $seed step $step dist $distVariant ko $ko n $numPeriods state ${ctl.getState()} " +
                "model $state period ${ctl.getPeriod()}: $msg",
        )

        // ---- Reference values ----

        fun legacyPlaying(p: LegacyPeriod): Long {
            val t = if (p.open) timer.valueMs() else p.endTimerMs
            var c = if (p.open) clock.valueMs() else p.endClockMs
            if (c < 0) c = 0
            var pl = t - p.baseTimerMs
            if (pl < 0) pl = 0
            return if (pl > c) c else pl
        }

        fun lenMs(): Long = (if (period > numPeriods) etLen else halfLen) * 60000L

        fun homeKicks(home: Boolean): Int = kicks.count { it == home }

        // ---- Model transitions (today's start() / stop() points) ----

        fun beginPeriod() {
            recs.add(LegacyPeriod(period, timer.valueMs(), met.distanceM))
        }

        fun closePeriod() {
            val p = recs.last()
            p.open = false
            p.endTimerMs = timer.valueMs()
            p.endClockMs = clock.valueMs()
            p.endDist = met.distanceM
        }

        fun endMatch() {
            timer.stop() // save(), discard() and exit stop the timer
            state = Id.PRE_MATCH
            period = 0
            clock.reset()
            recs = mutableListOf()
            kicks = mutableListOf()
            locked = false
            endReason = null
        }

        fun recordLapBoundary() {
            expLaps.add(ctl.getPeriod() to MatchFacts.secU16(ctl.stoppageMs()))
        }

        // ---- Intents ----

        fun advance() {
            val ms = 1000L * rng.intIn(1, 180)
            if (!distVariant || timer.running) {
                val d = met.distanceM
                if (d != null) met.distanceM = d + rng.intIn(0, 400).toDouble()
            }
            time.advance(ms)
            met.hr = if (rng.intIn(0, 9) == 0) null else rng.intIn(80, 190)
            met.speedMps = if (rng.intIn(0, 9) == 0) null else rng.intIn(0, 90).toDouble() / 10.0
            // Model tick: end-of-half alert, then PLAYING samples.
            if (clock.running && !alertFired && clock.valueMs() >= lenMs()) {
                alertFired = true
                expEndOfHalf++
            }
            if (state == Id.PLAYING && recs.isNotEmpty()) {
                val p = recs.last()
                val hr = met.hr
                if (hr != null) {
                    p.hrSum += hr
                    p.hrCount++
                    val mx = p.maxHr
                    if (mx == null || hr > mx) p.maxHr = hr
                }
                val sp = met.speedMps
                if (sp != null) {
                    val ms2 = p.maxSpeed
                    if (ms2 == null || sp > ms2) p.maxSpeed = sp
                }
            }
            ctl.tick()
        }

        fun kickoff() {
            ctl.onButton()
            timer.start()
            scoreOn = scoreSetting
            period = 1
            clock.reset()
            clock.start()
            alertFired = false
            locked = false
            endReason = null
            kicks = mutableListOf()
            beginPeriod()
            state = Id.PLAYING
        }

        fun sideline() {
            ctl.onButton()
            timer.stop()
            state = Id.PAUSED
        }

        fun onPitch(byTap: Boolean) {
            if (byTap) {
                ctl.onResumeTapped()
                if (locked) return
            } else {
                ctl.onButton()
            }
            timer.start()
            state = Id.PLAYING
        }

        fun stopTap() {
            ctl.onStopTapped()
            if (!locked) {
                endReason = EndReason.STOPPED
                state = Id.SUMMARY
            }
        }

        fun endHalf() {
            ctl.onEndHalfConfirmed()
            clock.stop()
            timer.stop()
            closePeriod()
            if (period == numPeriods + 2 || (period == numPeriods && ko)) {
                state = Id.FULL_TIME
            } else if (period == numPeriods) {
                endReason = EndReason.FINISHED
                locked = false
                state = Id.SUMMARY
            } else {
                state = Id.HALFTIME
            }
        }

        fun goal() {
            ctl.onGoal(rng.bool())
            if (scoreOn && !locked) expGoalTick++
        }

        fun toggleLock() {
            val on = !locked
            ctl.setLocked(on)
            if (!on || state == Id.PLAYING || state == Id.PAUSED || state == Id.HALFTIME || state == Id.SHOOTOUT) {
                locked = on
            }
        }

        fun toggleKnockout() {
            ko = !ko
            ctl.applyKnockout(ko)
        }

        fun nextKickoff() {
            recordLapBoundary()
            ctl.onButton()
            period++
            clock.reset()
            clock.start()
            alertFired = false
            timer.start()
            beginPeriod()
            state = Id.PLAYING
        }

        fun endMatchInBreak() {
            ctl.onEndMatchConfirmed()
            endReason = if (state == Id.FULL_TIME) EndReason.FINISHED else EndReason.ENDED_AT_HALFTIME
            locked = false
            state = Id.SUMMARY
        }

        fun extraTime() {
            ctl.onExtraTimeChosen()
            if (period == numPeriods) state = Id.HALFTIME
        }

        fun penalties() {
            ctl.onPenaltiesChosen()
            kicks = mutableListOf()
            state = Id.SHOOTOUT
        }

        fun decided(): Boolean = ctl.shootout()?.isDecided() == true

        fun kick() {
            val home = rng.bool()
            val was = decided()
            ctl.onKick(home, rng.bool())
            if (!locked && homeKicks(home) < MAX_KICKS) {
                kicks.add(home)
                expGoalTick++
            }
            if (!was && decided()) expDecided++
        }

        fun undoKick() {
            val was = decided()
            ctl.onUndoKick()
            if (kicks.isNotEmpty()) kicks.removeAt(kicks.size - 1)
            if (!was && decided()) expDecided++
        }

        fun endShootout() {
            ctl.onEndShootoutConfirmed()
            endReason = EndReason.ENDED_AT_SHOOTOUT
            locked = false
            state = Id.SUMMARY
        }

        fun leaveSummary(byButton: Boolean) {
            if (byButton) ctl.onButton() else ctl.onSummaryDone()
            state = Id.SAVE_MENU
        }

        fun resume() {
            ctl.onResumeChosen()
            val why = endReason
            endReason = null
            when (why) {
                EndReason.ENDED_AT_HALFTIME -> state = Id.HALFTIME
                EndReason.ENDED_AT_SHOOTOUT -> state = Id.SHOOTOUT
                else -> {
                    if (why == EndReason.FINISHED) {
                        clock.start()
                        recs.last().open = true // reopen, baselines kept
                    }
                    timer.start()
                    state = Id.PLAYING
                }
            }
        }

        fun save() {
            recordLapBoundary()
            ctl.onSaveChosen()
            endMatch()
        }

        fun discard() {
            ctl.onDiscardConfirmed()
            endMatch()
        }

        fun appExit() {
            recordLapBoundary()
            ctl.onAppExit()
            endMatch()
        }

        fun act() {
            val a = rng.intIn(0, 9)
            when (state) {
                Id.PRE_MATCH -> when {
                    a <= 5 -> kickoff()
                    a == 6 -> toggleKnockout()
                    a == 7 -> {
                        scoreSetting = !scoreSetting
                        ctl.applyScoreEnabled(scoreSetting)
                    }
                    a == 8 -> {
                        halfLen = rng.intIn(1, 10)
                        ctl.applyHalfLength(halfLen)
                        if (etLen > halfLen) etLen = halfLen // a lower Half Length lowers the ET Length
                    }
                    else -> advance()
                }
                Id.PLAYING -> when {
                    a <= 3 -> advance()
                    a <= 5 -> sideline()
                    a == 6 -> goal()
                    a == 7 -> toggleLock()
                    a == 8 || rng.intIn(0, 5) != 0 -> endHalf()
                    else -> appExit()
                }
                Id.PAUSED -> when {
                    a <= 2 -> advance()
                    a == 3 -> onPitch(false)
                    a == 4 -> onPitch(true)
                    a == 5 -> if (rng.intIn(0, 2) == 0) stopTap() else onPitch(false)
                    a <= 7 -> endHalf()
                    a == 8 -> goal()
                    else -> {
                        val b = rng.intIn(0, 5)
                        if (b == 0) appExit() else if (b <= 2) toggleKnockout() else toggleLock()
                    }
                }
                Id.HALFTIME -> when {
                    a <= 3 -> advance()
                    a <= 7 -> nextKickoff()
                    a == 8 -> endMatchInBreak()
                    rng.intIn(0, 3) == 0 -> appExit()
                    else -> toggleLock()
                }
                Id.FULL_TIME -> when {
                    a <= 1 -> advance()
                    a <= 4 -> extraTime()
                    a <= 7 -> penalties()
                    a == 8 -> endMatchInBreak()
                    else -> appExit()
                }
                Id.SHOOTOUT -> when {
                    a == 0 -> advance()
                    a <= 6 -> kick()
                    a == 7 -> undoKick()
                    a == 8 -> toggleLock()
                    else -> endShootout()
                }
                Id.SUMMARY -> when {
                    a <= 3 -> advance()
                    a <= 6 -> leaveSummary(true)
                    a <= 8 -> leaveSummary(false)
                    else -> appExit()
                }
                Id.SAVE_MENU -> when {
                    a <= 1 -> advance()
                    a <= 5 -> resume()
                    a <= 7 -> save()
                    a == 8 -> discard()
                    else -> appExit()
                }
            }
        }

        // ---- Checks ----

        fun checkStats() {
            val all = ctl.periodStats()
            if (all.size != recs.size) fail("periodStats size ${all.size}, model ${recs.size}")
            var sum = 0L
            for (k in recs.indices) {
                val p = recs[k]
                val s = all[k]
                val play = legacyPlaying(p)
                sum += play
                if (s.period != p.period) fail("periodStats[$k].period ${s.period}, model ${p.period}")
                if (s.playingMs != play) fail("periodStats[$k].playingMs ${s.playingMs}, legacy $play")
                val avg = if (play > 0 && p.hrCount > 0) (2 * p.hrSum + p.hrCount) / (2 * p.hrCount) else null
                if (s.avgHr != avg) fail("periodStats[$k].avgHr ${s.avgHr}, model $avg")
                val mx = if (play > 0) p.maxHr else null
                if (s.maxHr != mx) fail("periodStats[$k].maxHr ${s.maxHr}, model $mx")
                val msp = if (play > 0) p.maxSpeed else null
                if (s.maxSpeedMps != msp) fail("periodStats[$k].maxSpeedMps ${s.maxSpeedMps}, model $msp")
                if (distVariant) {
                    val e = if (p.open) met.distanceM else p.endDist
                    val b = p.beginDist
                    val dist = if (play > 0 && e != null && b != null) e - b else null
                    if (s.distanceM != dist) fail("periodStats[$k].distanceM ${s.distanceM}, d(end) - d(begin) $dist")
                }
            }
            val cur = if (recs.isNotEmpty()) legacyPlaying(recs.last()) else 0L
            if (ctl.periodPlayingMs() != cur) fail("periodPlayingMs ${ctl.periodPlayingMs()}, legacy $cur")
            val tot = ctl.totalPlayingMs()
            if (state == Id.PRE_MATCH) {
                if (tot != null) fail("totalPlayingMs $tot in PreMatch, expected null")
            } else if (tot == null || tot != sum) {
                fail("totalPlayingMs $tot, legacy $sum")
            }
        }

        fun checkLaps() {
            val got = rec.factsAtLapClose.map { it?.period to it?.stoppageSec }
            if (got != expLaps) fail("closedLaps $got, expected $expLaps")
        }

        fun verify() {
            if (ctl.getState() != state) fail("state differs from the intents")
            if (ctl.getPeriod() != period) fail("period, model $period")
            if (ctl.clockMs() != clock.valueMs()) fail("clockMs ${ctl.clockMs()}, model ${clock.valueMs()}")
            if (ctl.isLocked() != locked) fail("locked ${ctl.isLocked()}, model $locked")
            if (alr.endOfHalfCount != expEndOfHalf || alr.goalTickCount != expGoalTick ||
                alr.shootoutDecidedCount != expDecided
            ) {
                fail(
                    "alerts endOfHalf/goalTick/decided ${alr.endOfHalfCount}/${alr.goalTickCount}/" +
                        "${alr.shootoutDecidedCount}, expected $expEndOfHalf/$expGoalTick/$expDecided",
                )
            }
            checkStats()
            checkLaps()
        }

        fun run() {
            verify()
            step = 1
            while (step <= TRACE_STEPS) {
                act()
                verify()
                step++
            }
        }
    }

    private fun runRange(dist: Boolean, from: Int) {
        val errors = mutableListOf<String>()
        val to = from + TRACES_PER_TEST
        for (i in from until to) {
            try {
                EqTrace(SEED_BASE + i, dist).run()
            } catch (e: Fail) {
                if (errors.size < 3) errors.add(e.message ?: "") // detail for the first few
                else errors.add("seed ${SEED_BASE + i} failed")
            }
        }
        if (errors.isNotEmpty()) {
            fail(
                "seeds ${SEED_BASE + from}..${SEED_BASE + to - 1} dist $dist: ${errors.size} failing traces\n" +
                    errors.joinToString("\n"),
            )
        }
    }

    // ---- Playing Time, HR, speed, states, laps, alerts (distance free) ----

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.1, 3.2, 3.4, 3.6, 3.9, 3.11, 3.12 (in-match-focus-loss-hardening)**
    @Test fun playingTimeEquivalenceA() = runRange(false, 0)

    @Test fun playingTimeEquivalenceB() = runRange(false, TRACES_PER_TEST)

    @Test fun playingTimeEquivalenceC() = runRange(false, 2 * TRACES_PER_TEST)

    @Test fun playingTimeEquivalenceD() = runRange(false, 3 * TRACES_PER_TEST)

    @Test fun playingTimeEquivalenceE() = runRange(false, 4 * TRACES_PER_TEST)

    // ---- Distance variant: distance moves only while the legacy timer runs ----

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.5, 3.12 (in-match-focus-loss-hardening)**
    @Test fun playingTimeDistanceEquivalenceA() = runRange(true, 5 * TRACES_PER_TEST)

    @Test fun playingTimeDistanceEquivalenceB() = runRange(true, 6 * TRACES_PER_TEST)

    @Test fun playingTimeDistanceEquivalenceC() = runRange(true, 7 * TRACES_PER_TEST)

    @Test fun playingTimeDistanceEquivalenceD() = runRange(true, 8 * TRACES_PER_TEST)

    @Test fun playingTimeDistanceEquivalenceE() = runRange(true, 9 * TRACES_PER_TEST)

    private companion object {
        const val SEED_BASE = 63000
        const val TRACE_STEPS = 50
        const val TRACES_PER_TEST = 20
        const val MAX_KICKS = 30
    }
}
