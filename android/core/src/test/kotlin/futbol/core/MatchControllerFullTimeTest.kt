package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerFullTimeTest.mc: FULL_TIME, Extra time and the knockout
// facts (extra-time-and-penalties Req 1.1, 1.3, 1.4, 1.9-1.11, 2.3, 7.6, 7.7, 8.2-8.4, 11.8).
// Re-expressed: `rec.etLen/penHome/penAway/numPeriods` read `rec.facts`; `closedLaps` is
// `factsAtLapClose`; "setKnockoutFields count == 0" becomes "knockout facts null"; the
// "setKnockoutFields count == 2" check is dropped (the Kotlin fake keeps no per-kind count;
// the (0, 255, 255) facts at save are still checked).
class MatchControllerFullTimeTest {
    private fun rig(knockout: Boolean) = ControllerRig().also {
        it.ctl.applyHalfLength(6)
        it.ctl.applyEtLength(5)
        it.ctl.applyKnockout(knockout)
    }

    private fun ControllerRig.playPeriod(ms: Long) {
        ctl.onButton()
        time.advance(ms)
        ctl.onEndHalfConfirmed()
        time.advance(30000)
    }

    private fun ControllerRig.specKo() = rec.createdFields?.knockoutFields == true

    private fun ControllerRig.ko(et: Int?, ph: Int?, pa: Int?) =
        assertEquals(Triple(et, ph, pa), Triple(rec.facts?.etLen, rec.facts?.penHome, rec.facts?.penAway), "knockout facts")

    @Test
    fun knockoutOnFullMatchToShootout() {
        val r = rig(true)
        val c = r.ctl
        r.playPeriod(60000)
        assertEquals(Id.HALFTIME, c.getState())
        assertTrue(r.specKo(), "spec knockout off")
        r.ko(0, 255, 255)
        r.playPeriod(60000)
        assertEquals(Id.FULL_TIME, c.getState())
        assertTrue(!r.gps.enabled && r.rec.started, "GPS on or timer off in FULL_TIME")
        assertEquals(1, r.rec.count("addLap"))
        assertTrue(c.offersExtraTime())
        assertEquals(Periods.BreakKind.BREAK_FULL_TIME, c.breakKind())
        assertFalse(c.applyNumPeriods(3), "numPeriods change in FULL_TIME")
        c.onExtraTimeChosen()
        assertTrue(c.getState() == Id.HALFTIME && c.etPlayed(), "no ET Break")
        assertEquals(Periods.BreakKind.BREAK_ET, c.breakKind())
        r.ko(5, 255, 255)
        assertFalse(c.applyNumPeriods(3), "numPeriods change after ET")
        c.applyEtLength(6)
        r.ko(6, 255, 255)
        r.playPeriod(400000) // ET1, 40 s stoppage
        assertEquals(Id.HALFTIME, c.getState())
        assertEquals(Periods.BreakKind.BREAK_ET_HALF_TIME, c.breakKind())
        r.playPeriod(360000) // ET2
        assertEquals(Id.FULL_TIME, c.getState())
        assertFalse(c.offersExtraTime())
        c.onExtraTimeChosen()
        assertEquals(Id.FULL_TIME, c.getState(), "Extra time accepted after ET2")
        c.onPenaltiesChosen()
        assertTrue(c.getState() == Id.SHOOTOUT && c.shootout() != null)
        assertTrue(!r.gps.enabled && r.rec.started)
        c.onAppExit()
        val laps = r.rec.factsAtLapClose
        assertTrue(r.rec.saved && laps.size == 4, "laps $laps")
        assertTrue(laps[2]?.period == 3 && laps[2]?.stoppageSec == 40, "ET1 lap ${laps[2]}")
        r.ko(6, 0, 0)
        assertEquals(2, r.rec.facts?.numPeriods)
    }

    @Test
    fun knockoutTurnedOnLaterEndMatchResume() {
        val r = rig(false)
        val c = r.ctl
        r.playPeriod(60000)
        c.applyKnockout(true)
        r.playPeriod(60000)
        assertEquals(Id.FULL_TIME, c.getState())
        assertFalse(r.specKo(), "spec knockout on")
        c.onEndMatchConfirmed()
        assertTrue(c.getState() == Id.SUMMARY && c.endReason() == MatchState.EndReason.FINISHED)
        val frozen = c.summaryElapsedMs()
        r.time.advance(60000)
        c.tick()
        assertEquals(frozen, c.summaryElapsedMs(), "Elapsed not frozen")
        c.onSummaryDone()
        val enables = r.gps.enableCalls
        val clock = c.clockMs()
        c.onResumeChosen()
        assertTrue(c.getState() == Id.PLAYING && c.getPeriod() == 2)
        assertTrue(r.gps.enabled && r.gps.enableCalls == enables + 1, "GPS not on")
        assertTrue(r.rec.started && r.rec.count("addLap") == 1)
        r.time.advance(1000)
        assertEquals(clock + 1000, c.clockMs())
        c.onButton()
        c.onEndHalfConfirmed()
        c.onPenaltiesChosen()
        c.onAppExit()
        assertNull(r.rec.facts?.etLen, "knockout facts written")
        assertNull(r.rec.facts?.penHome)
    }

    @Test
    fun knockoutOffAtEndHalfFinishes() {
        val r = rig(true)
        val c = r.ctl
        r.playPeriod(60000)
        c.applyKnockout(false)
        r.playPeriod(60000)
        assertTrue(c.getState() == Id.SUMMARY && c.endReason() == MatchState.EndReason.FINISHED)
        val disables = r.gps.disableCalls
        c.onSummaryDone()
        c.onResumeChosen()
        assertTrue(r.gps.enableCalls == 2 && r.gps.disableCalls == disables, "GPS calls changed on Resume")
        c.onButton()
        c.onEndHalfConfirmed()
        c.onSummaryDone()
        assertTrue(c.onSaveChosen())
        r.ko(0, 255, 255)
    }

    @Test
    fun resumeInEtBreakKeepsNumPeriods() {
        val r = rig(true)
        val c = r.ctl
        r.playPeriod(60000)
        r.playPeriod(60000)
        c.onExtraTimeChosen()
        r.time.advance(20000)
        c.onEndMatchConfirmed()
        assertEquals(MatchState.EndReason.ENDED_AT_HALFTIME, c.endReason())
        c.onSummaryDone()
        val calls = r.rec.calls.size
        c.onResumeChosen()
        assertTrue(c.getState() == Id.HALFTIME && c.breakKind() == Periods.BreakKind.BREAK_ET)
        assertEquals(2, c.numPeriods())
        assertEquals(listOf("start"), r.rec.calls.subList(calls, r.rec.calls.size))
        assertTrue(r.rec.started && !r.gps.enabled)
        assertEquals(20000L, c.halftimeMs())
    }
}
