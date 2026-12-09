package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerEndMatchTest.mc: endHalfDue() (Req 7.7) and End Match
// from Halftime (Req 1.6, 6.10, 7.8). Re-expressed: `closedLaps` [period, stoppageSec] is
// `factsAtLapClose`; `rec.numPeriods` is `rec.facts.numPeriods`.
class MatchControllerEndMatchTest {
    private fun rig(numPeriods: Int, halfLen: Int) = ControllerRig().also {
        it.ctl.applyNumPeriods(numPeriods)
        it.ctl.applyHalfLength(halfLen)
    }

    private fun ControllerRig.playToHalftime(n: Int, ms: Long) {
        for (p in 1..n) {
            ctl.onButton()
            time.advance(ms)
            ctl.onEndHalfConfirmed()
            if (p < n) time.advance(60000)
        }
    }

    private fun ControllerRig.laps(): List<Pair<Int, Int>> = rec.factsAtLapClose.map { (it?.period ?: -1) to (it?.stoppageSec ?: -1) }

    @Test
    fun endHalfDueAroundBoundary() {
        val r = rig(2, 1)
        val c = r.ctl
        assertFalse(c.endHalfDue(), "due in PreMatch")
        c.onButton()
        r.time.advance(59999)
        assertFalse(c.endHalfDue(), "due at 59999 ms")
        r.time.advance(1)
        assertTrue(c.endHalfDue(), "not due at 60000 ms")
        c.setLocked(true)
        assertTrue(c.endHalfDue(), "lock changes endHalfDue")
        c.setLocked(false)
        c.onButton()
        assertTrue(c.getState() == Id.PAUSED && !c.endHalfDue(), "due in Paused")
        c.onButton()
        assertTrue(c.endHalfDue(), "not due after resume")
        c.applyHalfLength(2)
        assertFalse(c.endHalfDue(), "due after Half Length raised")
        r.time.advance(60000)
        assertTrue(c.endHalfDue(), "not due at new Half Length")
        c.onEndHalfConfirmed()
        assertTrue(c.getState() == Id.HALFTIME && !c.endHalfDue(), "due in Halftime")
    }

    @Test
    fun endMatchAfterOnePeriodSavesOneLap() {
        val r = rig(2, 1)
        val c = r.ctl
        r.playToHalftime(1, 90000)
        r.time.advance(120000)
        c.setLocked(true)
        val calls = r.rec.calls.size
        val gpsCalls = r.gps.enableCalls + r.gps.disableCalls
        c.onEndMatchConfirmed()
        assertEquals(Id.SUMMARY, c.getState())
        assertEquals(MatchState.EndReason.ENDED_AT_HALFTIME, c.endReason())
        assertTrue(c.getPeriod() == 1 && c.clockMs() == 90000L, "period/clock")
        assertFalse(c.isLocked(), "lock not cleared")
        assertEquals(listOf("stop"), r.rec.calls.subList(calls, r.rec.calls.size))
        assertFalse(r.rec.started)
        assertTrue(!r.gps.enabled && r.gps.enableCalls + r.gps.disableCalls == gpsCalls, "GPS touched on End Match")
        assertEquals(0L, c.halftimeMs())
        val ps = c.periodStats()
        assertTrue(ps.size == 1 && ps[0].period == 1, "periodStats ${ps.size}")
        assertEquals(1, c.minNumPeriods())
        r.time.advance(30000)
        assertEquals(90000L, c.clockMs(), "clock moved in Summary")
        c.onSummaryDone()
        assertTrue(c.getState() == Id.SAVE_MENU && c.minNumPeriods() == 1)
        assertTrue(c.onSaveChosen(), "save failed")
        assertEquals(listOf(1 to 30), r.laps())
        assertEquals(0, r.rec.count("addLap"))
        assertTrue(c.getState() == Id.PRE_MATCH && !r.gps.enabled, "not clean PreMatch")
    }

    @Test
    fun endMatchAfterTwoPeriodsSavesTwoLaps() {
        val r = rig(3, 1)
        val c = r.ctl
        r.playToHalftime(2, 75000)
        c.onEndMatchConfirmed()
        assertTrue(c.getState() == Id.SUMMARY && c.getPeriod() == 2)
        assertEquals(2, c.periodStats().size)
        c.onButton()
        assertTrue(c.onSaveChosen(), "save failed")
        assertEquals(listOf(1 to 15, 2 to 15), r.laps())
        assertEquals(1, r.rec.count("addLap"))
    }

    @Test
    fun resumeAfterEndMatchReturnsToHalftime() {
        val r = rig(2, 1)
        val c = r.ctl
        r.playToHalftime(1, 70000)
        r.time.advance(120000)
        c.onEndMatchConfirmed()
        r.time.advance(300000)
        c.onSummaryDone()
        r.time.advance(5000)
        val calls = r.rec.calls.size
        c.onResumeChosen()
        assertEquals(Id.HALFTIME, c.getState())
        assertTrue(c.getPeriod() == 1 && c.clockMs() == 70000L && c.endReason() == null)
        assertEquals(120000L, c.halftimeMs())
        assertEquals(listOf("start"), r.rec.calls.subList(calls, r.rec.calls.size))
        assertTrue(r.rec.started)
        assertFalse(r.gps.enabled, "GPS on after Resume")
        assertEquals(2, c.minNumPeriods())
        r.time.advance(10000)
        assertTrue(c.halftimeMs() == 130000L && c.clockMs() == 70000L)
        c.onButton()
        assertTrue(c.getState() == Id.PLAYING && c.getPeriod() == 2 && c.clockMs() == 0L, "kickoff after Resume")
        assertTrue(r.gps.enabled && r.rec.started)
        assertEquals(listOf(1 to 10), r.laps())
    }

    @Test
    fun resumeAfterEndMatchRaisesNumPeriods() {
        val r = rig(2, 1)
        val c = r.ctl
        r.playToHalftime(1, 30000)
        c.onEndMatchConfirmed()
        c.onSummaryDone()
        assertTrue(c.applyNumPeriods(1), "numPeriods 1 rejected in SaveMenu (min k)")
        c.onResumeChosen()
        assertEquals(Id.HALFTIME, c.getState())
        assertEquals(2, r.settings.numPeriods())
        assertEquals(2, r.rec.facts?.numPeriods, "numPeriods fact")
    }

    @Test
    fun endMatchIgnoredOutsideHalftime() {
        val r = rig(1, 1)
        val c = r.ctl
        for (k in 0 until 5) {
            when (k) {
                1, 2 -> c.onButton()
                3 -> c.onEndHalfConfirmed()
                4 -> c.onSummaryDone()
            }
            val st = c.getState()
            val calls = r.rec.calls.size
            val facts = r.rec.updateFactsCount
            val reason = c.endReason()
            c.onEndMatchConfirmed()
            assertTrue(
                c.getState() == st && c.endReason() == reason && r.rec.calls.size == calls && r.rec.updateFactsCount == facts,
                "End Match acted in state $st",
            )
        }
    }

    @Test
    fun appExitAfterEndMatchSavesKLaps() {
        val r = rig(3, 1)
        val c = r.ctl
        r.playToHalftime(2, 60000)
        c.onEndMatchConfirmed()
        c.onAppExit()
        assertTrue(c.getState() == Id.PRE_MATCH && !r.gps.enabled)
        assertEquals(1, r.rec.count("save"))
        assertEquals(listOf(1 to 0, 2 to 0), r.laps())
    }
}
