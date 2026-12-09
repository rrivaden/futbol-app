package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerPeriodLengthPropertyTest.mc.
// Property 3 (extra-time-and-penalties task 5.2; Req 2.5, 2.6, 2.7, 2.9, 3.6). One iteration:
// random Half Length (1..60) and ET Length (1..Half Length; a lower Half Length lowers it),
// Knockout on, P1 -> Halftime -> P2 -> FULL_TIME -> Extra time -> ET1 -> ET Halftime -> ET2 ->
// FULL_TIME, with at most 6 random steps plus one forced crossing per Period. Each step
// advances the clock in whole seconds, toggles pause, or changes a length, then ticks and
// checks the model. Same seeds and draw order as the Garmin test.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose`; `rec.lapPeriod`,
// `rec.lapStoppageSec`, `rec.etLen`, `rec.halfLen` read `rec.facts`. The Kotlin fake keeps no
// per-kind push count, so "setKnockoutFields pushes" is the updateFacts delta of a length change
// minus its one session push (applyHalfLength in a Session always pushes the session facts).
// The four Garmin watchdog splits (4 x 25 seeds) are one test.
// **Validates: Requirements 2.5, 2.6, 2.7, 2.9, 3.6 (extra-time-and-penalties)**
class MatchControllerPeriodLengthPropertyTest {
    private class Fail(msg: String) : Exception(msg)

    private class PlRun(val seed: Int) {
        val r = ControllerRig()
        val ctl = r.ctl
        val rng = Prng(seed)
        var step = 0
        var h = 1 + rng.next() % 60 // model Half Length (min)
        var e = 1 + rng.next() % h // model ET Length (min), 1..Half Length
        var clock = 0L // model clock (ms) in this Period
        var fired = false // model alert latch for this Period
        var expAlerts = 0
        var prevStopSec = 0

        init {
            ctl.applyHalfLength(h)
            ctl.applyEtLength(e)
            ctl.applyKnockout(true)
        }

        fun fail(msg: String): Nothing = throw Fail("seed $seed step $step h $h e $e clock $clock: $msg")

        fun lenMs(p: Int): Long = (if (p > N) e else h) * 60000L

        fun advance(ms: Long) {
            r.time.advance(ms)
            clock += ms
        }

        /** Advance to at least the Period Length plus 0..60 s. */
        fun crossAdvance(p: Int) {
            val l = lenMs(p)
            advance((if (clock < l) l - clock else 0L) + 1000L * (rng.next() % 61))
        }

        fun check(p: Int) {
            val l = lenMs(p)
            if (ctl.getPeriod() != p) fail("period ${ctl.getPeriod()}")
            if (ctl.periodLengthMin() * 60000L != l || ctl.periodLengthMs() != l) fail("periodLengthMin ${ctl.periodLengthMin()}")
            if (ctl.clockMs() != clock) fail("clockMs ${ctl.clockMs()}")
            val due = ctl.getState() == Id.PLAYING && clock >= l
            if (ctl.endHalfDue() != due) fail("endHalfDue ${ctl.endHalfDue()}")
            val stop = if (clock > l) clock - l else 0L
            if (ctl.stoppageMs() != stop) fail("stoppageMs ${ctl.stoppageMs()}")
            if (r.alr.endOfHalfCount != expAlerts) fail("alerts ${r.alr.endOfHalfCount} expected $expAlerts")
        }

        fun tickModel(p: Int) {
            val st = ctl.getState()
            ctl.tick()
            if (!fired && clock >= lenMs(p)) {
                fired = true
                expAlerts++
            }
            if (ctl.getState() != st) fail("tick changed state")
            check(p)
        }

        fun randomStep(p: Int) {
            val a = rng.next() % 10
            if (a <= 5) {
                advance(1000L * (rng.next() % (lenMs(p) / 3000 + 1)))
            } else if (a == 6) {
                val want = if (ctl.getState() == Id.PLAYING) Id.PAUSED else Id.PLAYING
                ctl.onButton()
                if (ctl.getState() != want) fail("pause toggle")
            } else if (a == 7) {
                val v = 1 + rng.next() % h
                if (!ctl.applyEtLength(v)) fail("applyEtLength $v")
                e = v
                if (p > N && v * 60000L > clock) fired = false // re-armed in an ET Half only
            } else if (a == 8) {
                val v = 1 + rng.next() % 60
                if (!ctl.applyHalfLength(v)) fail("applyHalfLength $v")
                h = v
                if (p <= N && v * 60000L > clock) fired = false // re-armed in a Regulation Period only
                // A Half Length below the ET Length lowers the ET Length; in an ET Half that
                // re-arms the alert like applyEtLength.
                if (e > v) {
                    e = v
                    if (p > N && v * 60000L > clock) fired = false
                }
            } else {
                crossAdvance(p)
            }
            tickModel(p)
        }

        fun playPeriod(p: Int) {
            ctl.onButton()
            clock = 0L
            fired = false
            if (ctl.getState() != Id.PLAYING) fail("not PLAYING at start of P$p")
            if (p > 1) {
                val laps = r.rec.factsAtLapClose
                val last = laps.lastOrNull()
                if (laps.size != p - 1 || last?.period != p - 1 || last?.stoppageSec != prevStopSec) {
                    fail("closed laps ${laps.map { it?.period to it?.stoppageSec }}")
                }
            }
            check(p)
            val startAlerts = expAlerts
            val steps = 1 + rng.next() % 6
            for (i in 0 until steps) {
                step++
                randomStep(p)
            }
            if (expAlerts == startAlerts) {
                step++
                crossAdvance(p)
                tickModel(p)
            }
            step++
            val l = lenMs(p)
            prevStopSec = ((if (clock > l) clock - l else 0L) / 1000).toInt()
            ctl.onEndHalfConfirmed()
            val want = if (p == 1 || p == 3) Id.HALFTIME else Id.FULL_TIME
            if (ctl.getState() != want) fail("state after End half P$p ${ctl.getState()}")
            val f = r.rec.facts
            if (f?.period != p || f?.stoppageSec != prevStopSec) {
                fail("lap fields ${f?.period},${f?.stoppageSec} expected $prevStopSec")
            }
            // No alert while the clock is stopped in the break.
            r.time.advance(5000)
            ctl.tick()
            if (r.alr.endOfHalfCount != expAlerts) fail("alert in break")
        }

        fun run() {
            if (ctl.numPeriods() != N) fail("numPeriods ${ctl.numPeriods()}")
            for (p in 1..4) {
                if (p == 3) {
                    ctl.onExtraTimeChosen()
                    if (ctl.getState() != Id.HALFTIME) fail("Extra time not accepted")
                }
                playPeriod(p)
            }
        }
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    @Test
    fun periodLengthRulesClock() {
        val failures = ArrayList<String>()
        for (i in 0 until 100) {
            try {
                PlRun(SEED_BASE + i).run()
            } catch (ex: Fail) {
                failures.add(ex.message ?: "")
            }
        }
        assertTrue(failures.isEmpty(), "${failures.size} failing seeds: ${failures.take(3)}")
    }

    /** Half Length 20, ET Length 15, Knockout on, both Regulation Periods to 20:00, Extra time, ET1 kickoff. */
    private fun etRun(): PlRun {
        val r = PlRun(SEED_BASE)
        val c = r.ctl
        c.applyHalfLength(20)
        c.applyEtLength(15)
        c.applyKnockout(true)
        for (p in 1..2) {
            c.onButton()
            r.r.time.advance(20 * 60000L)
            c.tick()
            c.onEndHalfConfirmed()
        }
        c.onExtraTimeChosen()
        c.onButton()
        return r
    }

    /** Knockout pushes made by one applyHalfLength call in a Session (its delta minus the session push). */
    private fun PlRun.koPushesOf(action: () -> Boolean): Pair<Boolean, Int> {
        val before = r.rec.updateFactsCount
        val ok = action()
        return ok to (r.rec.updateFactsCount - before - 1)
    }

    // Lowering the Half Length below the ET Length during an ET Half lowers the Period Length at
    // once and pushes et_length; the alert follows the applyEtLength rule. Raising the Half
    // Length leaves the ET Length.
    @Test
    fun halfLengthLowersEtLengthInEtHalf() {
        val r = etRun()
        val c = r.ctl
        assertTrue(c.getState() == Id.PLAYING && c.getPeriod() == 3, "not in ET1: state ${c.getState()} period ${c.getPeriod()}")
        assertTrue(c.periodLengthMin() == 15, "ET1 length ${c.periodLengthMin()}")
        val alerts = r.r.alr.endOfHalfCount
        r.r.time.advance(5 * 60000L)
        c.tick()
        val (ok10, ko10) = r.koPushesOf { c.applyHalfLength(10) }
        assertTrue(ok10, "applyHalfLength(10) rejected")
        assertTrue(r.r.settings.etLength() == 10, "etLength ${r.r.settings.etLength()} != 10")
        assertTrue(c.periodLengthMin() == 10, "periodLengthMin ${c.periodLengthMin()} != 10")
        assertTrue(r.r.rec.facts?.etLen == 10 && ko10 == 1, "et_length ${r.r.rec.facts?.etLen} != 10 after the Half Length change (ko pushes $ko10)")
        assertTrue(r.r.alr.endOfHalfCount == alerts, "alert before 10:00")
        r.r.time.advance(5 * 60000L) // 10:00
        c.tick()
        assertTrue(r.r.alr.endOfHalfCount == alerts + 1, "no alert at the lowered length 10:00")
        assertTrue(c.endHalfDue(), "endHalfDue false at 10:00")
        // Below the clock after the alert: Stoppage against 8:00, no new alert.
        assertTrue(c.applyHalfLength(8), "applyHalfLength(8) rejected")
        r.r.time.advance(1000)
        c.tick()
        assertTrue(r.r.alr.endOfHalfCount == alerts + 1, "alert fired again below the clock")
        assertTrue(c.periodLengthMin() == 8, "periodLengthMin ${c.periodLengthMin()} != 8")
        assertTrue(c.stoppageMs() == 2 * 60000L + 1000, "stoppageMs ${c.stoppageMs()}")
        assertTrue(r.r.rec.facts?.etLen == 8, "et_length ${r.r.rec.facts?.etLen} != 8")
        // Raising the Half Length: ET Length unchanged, no knockout push.
        val (ok30, ko30) = r.koPushesOf { c.applyHalfLength(30) }
        assertTrue(ok30, "applyHalfLength(30) rejected")
        assertTrue(c.periodLengthMin() == 8 && r.r.settings.etLength() == 8, "raise changed ET: ${c.periodLengthMin()}")
        assertTrue(ko30 == 0, "raise pushed knockout fields")
        // A Half Length at or above the ET Length: no knockout push.
        val (ok8, ko8) = r.koPushesOf { c.applyHalfLength(8) }
        assertTrue(ok8, "applyHalfLength(8) rejected")
        assertTrue(ko8 == 0, "Half Length 8 pushed knockout fields")
    }

    // Before the alert fired, a Half Length lowered below the clock in an ET Half makes the next
    // tick fire the alert once; the 2nd ET Half then uses the lowered length too.
    @Test
    fun halfLengthBelowClockInEtHalf() {
        val r = etRun()
        val c = r.ctl
        val alerts = r.r.alr.endOfHalfCount
        r.r.time.advance(3 * 60000L)
        c.tick()
        assertTrue(c.applyHalfLength(2), "applyHalfLength(2) rejected")
        assertTrue(c.periodLengthMin() == 2, "periodLengthMin ${c.periodLengthMin()} != 2")
        c.tick()
        c.tick()
        assertTrue(r.r.alr.endOfHalfCount == alerts + 1, "alerts ${r.r.alr.endOfHalfCount - alerts} != 1")
        c.onEndHalfConfirmed()
        c.onButton() // 2nd ET Half
        assertTrue(c.getPeriod() == 4 && c.periodLengthMin() == 2, "ET2 period ${c.getPeriod()} length ${c.periodLengthMin()}")
        r.r.time.advance(2 * 60000L)
        c.tick()
        assertTrue(r.r.alr.endOfHalfCount == alerts + 2, "no ET2 alert at 2:00")
        assertTrue(r.r.rec.facts?.etLen == 2, "et_length ${r.r.rec.facts?.etLen} != 2")
    }

    // In a Regulation Period, a Half Length below the ET Length lowers the ET Length for later ET
    // Halves; et_length stays 0 (no ET Half played yet) and the Regulation alert rule is unchanged.
    @Test
    fun halfLengthLowersEtLengthInRegulation() {
        val r = PlRun(SEED_BASE)
        val c = r.ctl
        c.applyHalfLength(20)
        c.applyEtLength(15)
        c.applyKnockout(true)
        c.onButton()
        r.r.time.advance(5 * 60000L)
        c.tick()
        val (ok, ko) = r.koPushesOf { c.applyHalfLength(10) }
        assertTrue(ok, "applyHalfLength(10) rejected")
        assertTrue(c.periodLengthMin() == 10, "P1 length ${c.periodLengthMin()}")
        assertTrue(r.r.settings.etLength() == 10, "etLength ${r.r.settings.etLength()}")
        assertTrue(r.r.rec.facts?.etLen == MatchFacts.ET_NOT_PLAYED && ko == 1,
            "et_length ${r.r.rec.facts?.etLen} pushes $ko")
        assertTrue(r.r.rec.facts?.halfLen == 10, "half_length ${r.r.rec.facts?.halfLen}")
        r.r.time.advance(5 * 60000L)
        c.tick()
        assertTrue(r.r.alr.endOfHalfCount == 1, "no P1 alert at 10:00")
    }

    companion object {
        const val SEED_BASE = 52000
        const val N = 2 // default Number of Periods
    }
}
