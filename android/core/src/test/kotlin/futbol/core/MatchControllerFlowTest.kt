package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.FakeAlerts
import futbol.core.testfakes.FakeGps
import futbol.core.testfakes.FakeJournal
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeMetrics
import futbol.core.testfakes.FakeRecorder
import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.FakeTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerFlowTest.mc: End Half (non-last and last), Halftime ->
// next Period, Resume from STOPPED and FINISHED, Save/Discard, tick (alert, sampling), lock,
// minNumPeriods, settings wrappers and onAppExit.
// Re-expressed: call logs drop the field calls; `lapPeriod`/`lapStoppageSec`/`halfLen`/
// `numPeriods` read `rec.facts`; `closedLaps` is `factsAtLapClose`. The Garmin FlowGps records
// the recorder call count at disable() to check "GPS off after the lap fields"; here it records
// the lifecycle call count and the facts at that moment.
class MatchControllerFlowTest {
    /** GPS port that records the recorder state when disabled, around a FakeGps. */
    private class FlowGps(private val rec: FakeRecorder, val inner: FakeGps = FakeGps()) : GpsPort by inner {
        var recCallsAtDisable: Int? = null
        var factsAtDisable: MatchFacts? = null

        override fun disable() {
            recCallsAtDisable = rec.calls.size
            factsAtDisable = rec.facts
            inner.disable()
        }
    }

    private class FlowRig {
        val time = FakeTime(1000)
        val rec = FakeRecorder(time)
        val met = FakeMetrics(rec)
        val gps = FlowGps(rec)
        val alr = FakeAlerts()
        val settings = SettingsModel(FakeStore()).also { it.load() }
        val ctl = MatchController(rec, met, gps, alr, time, settings, FakeJournal(), FakeLogger())
        var updates = 0
        var stateChanges = 0

        init {
            ctl.setOnUpdate { updates++ }
            ctl.setOnStateChange { stateChanges++ }
        }

        fun toHalftime(ms: Long): Boolean {
            ctl.onButton()
            time.advance(ms)
            ctl.onEndHalfConfirmed()
            return ctl.getState() == Id.HALFTIME
        }

        fun finishToSaveMenu(): Boolean {
            ctl.onEndHalfConfirmed()
            ctl.onSummaryDone()
            return ctl.getState() == Id.SAVE_MENU && ctl.endReason() == MatchState.EndReason.FINISHED
        }

        fun stopToSaveMenu(): Boolean {
            ctl.onButton()
            ctl.onStopTapped()
            ctl.onSummaryDone()
            return ctl.getState() == Id.SAVE_MENU && ctl.endReason() == MatchState.EndReason.STOPPED
        }

        fun callsFrom(from: Int): List<String> = rec.calls.subList(from, rec.calls.size).toList()

        fun laps(): List<Pair<Int, Int>> = rec.factsAtLapClose.map { (it?.period ?: -1) to (it?.stoppageSec ?: -1) }
    }

    @Test
    fun endHalfToHalftimeThenNextPeriod() {
        val r = FlowRig()
        assertTrue(r.toHalftime(46 * 60000L), "not Halftime")
        assertEquals(listOf("create", "start"), r.rec.calls) // Garmin callsFrom(3) == ["setLapFields"]
        assertTrue(r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 60, "lap facts not 1/60")
        assertTrue(r.rec.factsAtLapClose.isEmpty(), "lap closed at End Half")
        assertTrue(r.rec.started && !r.gps.inner.enabled, "recorder stopped or GPS on")
        // GPS off after the lap facts: the facts at disable() already carry Period 1 / 60 s.
        assertTrue(r.gps.factsAtDisable?.stoppageSec == 60 && r.gps.recCallsAtDisable == 2, "GPS off not after lap facts")
        r.time.advance(300000)
        assertEquals(46 * 60000L, r.ctl.clockMs(), "clock moved in Halftime")
        assertEquals(300000L, r.ctl.halftimeMs())
        assertEquals(46 * 60000L, r.ctl.periodPlayingMs())
        val ps = r.ctl.periodStats()
        assertTrue(ps.size == 1 && ps[0].period == 1 && ps[0].stoppageMs == 60000L, "period 1 record wrong")
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.rec.calls.size == 2 && r.ctl.getState() == Id.HALFTIME, "End Half acted in Halftime")
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.getPeriod() == 2, "not Playing Period 2")
        assertEquals(listOf("addLap"), r.callsFrom(2))
        assertEquals(listOf(1 to 60), r.laps())
        assertTrue(r.gps.inner.enabled && r.rec.started && r.ctl.clockMs() == 0L, "kickoff resets wrong")
        assertEquals(0L, r.ctl.halftimeMs())
        r.time.advance(10000)
        assertTrue(r.ctl.clockMs() == 10000L && r.ctl.periodPlayingMs() == 10000L)
        assertEquals(2, r.ctl.periodStats().size)
        assertEquals(46 * 60000L + 10000, r.ctl.totalPlayingMs())
    }

    @Test
    fun endHalfFromPaused() {
        val r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.ctl.onButton()
        r.time.advance(30000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(Id.HALFTIME, r.ctl.getState())
        assertEquals(listOf("create", "start"), r.rec.calls)
        assertTrue(r.ctl.clockMs() == 90000L && r.ctl.periodPlayingMs() == 60000L, "clock/playing time wrong")
        assertFalse(r.gps.inner.enabled)
    }

    @Test
    fun endHalfLastToSummary() {
        val r = FlowRig()
        assertTrue(r.ctl.applyNumPeriods(1))
        r.ctl.onButton()
        r.time.advance(47 * 60000L)
        r.ctl.setLocked(true)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.SUMMARY && r.ctl.endReason() == MatchState.EndReason.FINISHED)
        assertEquals(listOf("stop"), r.callsFrom(2))
        assertTrue(r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 120, "lap facts")
        assertFalse(r.ctl.isLocked(), "lock not cleared on Summary")
        assertTrue(r.gps.inner.enabled, "GPS off in Summary")
        r.time.advance(60000)
        assertEquals(47 * 60000L, r.ctl.clockMs())
        r.ctl.setLocked(true)
        assertFalse(r.ctl.isLocked(), "lock accepted in Summary")
    }

    @Test
    fun resumeFromFinished() {
        val r = FlowRig()
        r.ctl.applyNumPeriods(1)
        r.ctl.onButton()
        r.time.advance(45 * 60000L)
        assertTrue(r.finishToSaveMenu())
        r.time.advance(120000)
        val n = r.rec.calls.size
        r.ctl.onResumeChosen()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.endReason() == null && r.ctl.getPeriod() == 1)
        assertEquals(listOf("start"), r.callsFrom(n))
        assertEquals(45 * 60000L, r.ctl.clockMs())
        r.time.advance(30000)
        assertEquals(45 * 60000L + 30000, r.ctl.clockMs())
        val ps = r.ctl.periodStats()
        assertTrue(ps.size == 1 && ps[0].playingMs == 45 * 60000L + 30000, "reopened record wrong")
        assertEquals(45 * 60000L + 30000, r.ctl.totalPlayingMs(), "total counts record twice")
        assertTrue(r.finishToSaveMenu())
        assertTrue(r.ctl.onSaveChosen())
        assertTrue(r.rec.count("addLap") == 0 && r.rec.factsAtLapClose.size == 1, "laps ${r.rec.factsAtLapClose}")
    }

    @Test
    fun resumeFromStopped() {
        val r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.time.advance(40000)
        val n = r.rec.calls.size
        r.ctl.onResumeChosen()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.endReason() == null)
        assertEquals(listOf("start"), r.callsFrom(n))
        assertTrue(r.ctl.clockMs() == 100000L && r.ctl.periodPlayingMs() == 60000L, "clock or playing time wrong")
        assertTrue(r.rec.started && r.gps.inner.enabled)
    }

    @Test
    fun saveSuccess() {
        val r = FlowRig()
        assertTrue(r.toHalftime(46 * 60000L))
        r.ctl.onButton()
        r.time.advance(48 * 60000L)
        assertTrue(r.finishToSaveMenu())
        assertEquals(94 * 60000L, r.ctl.totalPlayingMs())
        val n = r.rec.calls.size
        val changes = r.stateChanges
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(listOf("save"), r.callsFrom(n))
        assertEquals(listOf(1 to 60, 2 to 180), r.laps())
        assertTrue(!r.gps.inner.enabled && r.gps.recCallsAtDisable == r.rec.calls.size, "GPS not off after save")
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && r.stateChanges == changes + 1)
        assertTrue(
            r.ctl.getPeriod() == 0 && r.ctl.clockMs() == 0L && r.ctl.endReason() == null &&
                r.ctl.totalPlayingMs() == null && r.ctl.periodStats().isEmpty(),
            "match not reset",
        )
        r.ctl.onButton()
        assertTrue(r.ctl.getPeriod() == 1 && r.ctl.periodStats().size == 1, "second match not clean")
    }

    @Test
    fun saveFailure() {
        val r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.rec.failSave = true
        assertFalse(r.ctl.onSaveChosen())
        assertTrue(r.ctl.getState() == Id.SAVE_MENU && r.ctl.endReason() == MatchState.EndReason.STOPPED)
        assertTrue(r.gps.inner.enabled && r.gps.inner.disableCalls == 0)
        r.rec.failSave = false
        assertTrue(r.ctl.onSaveChosen() && r.ctl.getState() == Id.PRE_MATCH, "retry failed")
        assertTrue(r.rec.saved && r.rec.factsAtLapClose.size == 1)
    }

    @Test
    fun discard() {
        val r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.rec.failDiscard = true
        assertFalse(r.ctl.onDiscardConfirmed())
        assertTrue(r.ctl.getState() == Id.SAVE_MENU && r.gps.inner.enabled)
        r.rec.failDiscard = false
        assertTrue(r.ctl.onDiscardConfirmed())
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && !r.gps.inner.enabled && r.rec.discarded && r.rec.count("save") == 0)
        assertTrue(!r.ctl.onDiscardConfirmed() && !r.ctl.onSaveChosen(), "save/discard allowed in PreMatch")
    }

    @Test
    fun tickAlert() {
        val r = FlowRig()
        r.ctl.applyHalfLength(1)
        r.ctl.onButton()
        r.time.advance(59000)
        r.ctl.tick()
        assertEquals(0, r.alr.endOfHalfCount, "alert before Half Length")
        r.ctl.onButton()
        r.time.advance(1000)
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "alert not fired at 60 s while paused")
        r.time.advance(10000)
        r.ctl.tick()
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "alert fired twice")
        val n = r.rec.calls.size
        val f = r.rec.updateFactsCount
        assertTrue(r.ctl.applyHalfLength(2))
        assertEquals(emptyList(), r.callsFrom(n))
        assertEquals(f + 1, r.rec.updateFactsCount, "session facts not pushed once")
        assertEquals(2, r.rec.facts?.halfLen, "half length fact not pushed")
        r.time.advance(49000)
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "re-armed alert fired early")
        r.time.advance(1000)
        r.ctl.tick()
        assertEquals(2, r.alr.endOfHalfCount, "re-armed alert did not fire")
        r.ctl.applyHalfLength(1)
        r.ctl.tick()
        assertEquals(2, r.alr.endOfHalfCount, "alert re-armed below the clock")
        assertTrue(!r.ctl.applyHalfLength(61) && r.settings.halfLength() == 1, "invalid half length accepted")
    }

    @Test
    fun tickSamplesOnlyWhilePlaying() {
        val r = FlowRig()
        r.ctl.onButton()
        r.time.advance(10000)
        r.met.hr = 150
        r.ctl.tick()
        r.ctl.onButton()
        r.met.hr = 200
        r.time.advance(10000)
        r.ctl.tick()
        assertEquals(200, r.ctl.snapshot().hr, "snapshot not from last tick")
        r.ctl.onButton()
        r.met.hr = 100
        r.time.advance(10000)
        val updates = r.updates
        r.ctl.tick()
        assertEquals(updates + 1, r.updates, "tick did not call update")
        val ps = r.ctl.periodStats()
        assertTrue(ps.size == 1 && ps[0].avgHr == 125 && ps[0].maxHr == 150, "paused sample counted: avg ${ps[0].avgHr} max ${ps[0].maxHr}")
        assertTrue(ps[0].playingMs == 20000L && ps[0].durationMs == 30000L, "times wrong")
    }

    @Test
    fun minNumPeriods() {
        val r = FlowRig()
        assertEquals(1, r.ctl.minNumPeriods())
        r.ctl.onButton()
        assertEquals(1, r.ctl.minNumPeriods())
        r.ctl.onButton()
        assertEquals(1, r.ctl.minNumPeriods())
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(2, r.ctl.minNumPeriods())
        assertTrue(!r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2)
        r.ctl.onButton()
        assertEquals(2, r.ctl.minNumPeriods())
        assertTrue(!r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2)
        assertTrue(r.ctl.applyNumPeriods(3) && r.rec.facts?.numPeriods == 3, "numPeriods 3 not applied/pushed")
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.HALFTIME && r.ctl.minNumPeriods() == 3)
        r.ctl.onButton()
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.SUMMARY && r.ctl.minNumPeriods() == 3)
    }

    @Test
    fun appExitSaves() {
        val r = FlowRig()
        r.ctl.onAppExit()
        assertTrue(r.rec.calls.isEmpty() && r.gps.inner.disableCalls == 1, "PreMatch exit touched recorder")
        assertEquals(0, r.rec.updateFactsCount)
        r.ctl.onButton()
        r.time.advance(50 * 60000L)
        val n = r.rec.calls.size
        r.ctl.onAppExit()
        assertEquals(listOf("stop", "save"), r.callsFrom(n))
        assertTrue(r.rec.saved && r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 300, "not saved with final lap facts")
        assertTrue(!r.gps.inner.enabled && r.gps.recCallsAtDisable == r.rec.calls.size, "GPS not off after save")
    }

    @Test
    fun lockStates() {
        val r = FlowRig()
        r.ctl.setLocked(true)
        assertFalse(r.ctl.isLocked(), "locked in PreMatch")
        r.ctl.onButton()
        r.ctl.setLocked(true)
        assertTrue(r.ctl.isLocked())
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.HALFTIME && r.ctl.isLocked())
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.isLocked())
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertEquals(Id.PAUSED, r.ctl.getState(), "Stop tap acted while locked")
        r.ctl.setLocked(false)
        assertFalse(r.ctl.isLocked())
        r.ctl.setLocked(true)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.SUMMARY && !r.ctl.isLocked(), "lock not cleared on Summary")
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.ctl.setLocked(true)
        r.ctl.onAppExit()
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && !r.ctl.isLocked(), "lock not cleared on PreMatch")
    }
}
