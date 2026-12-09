package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerLifecycleTest.mc: lifecycle intents (start, create
// failure, pause/resume by button and tap, Stop -> Summary(STOPPED), leaving Summary,
// disallowed intents being no-ops).
// Re-expressed: the Garmin log ["create", "setSessionFields", "start"] is the lifecycle log
// ["create", "start"] plus the session facts in `rec.facts` (halfLen, numPeriods, position,
// home, away).
class MatchControllerLifecycleTest {
    private val kickoffCalls = listOf("create", "start")

    private fun ControllerRig.kickoff() {
        ctl.onButton()
        assertEquals(Id.PLAYING, ctl.getState(), "kickoff")
    }

    @Test
    fun startFromPreMatch() {
        val r = ControllerRig(scoreOn = true)
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && r.ctl.getPeriod() == 0, "initial state not PreMatch/0")
        r.ctl.onButton()
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(Id.PLAYING, r.ctl.getState())
        assertEquals(1, r.ctl.getPeriod())
        assertTrue(r.rec.createdFields?.scoreFields == true, "score fields not requested")
        val f = r.rec.facts
        assertTrue(f != null && f.halfLen == 45 && f.numPeriods == 2 && f.position == 0, "session facts not 45/2/0: $f")
        assertTrue(f != null && f.home == 0 && f.away == 0, "score facts not 0-0")
        assertTrue(r.rec.started && r.gps.enabled, "recorder not started or GPS off")
        assertEquals(0L, r.ctl.clockMs(), "clock not 0 at kickoff")
        assertTrue(r.ctl.endReason() == null && !r.ctl.startFailed(), "stale flags")
        assertTrue(r.stateChanges == 1 && r.updates >= 1, "callbacks not fired")
        r.time.advance(5000)
        assertEquals(5000L, r.ctl.clockMs(), "clock not running")
    }

    @Test
    fun startWithoutScore() {
        val r = ControllerRig(scoreOn = false)
        r.kickoff()
        assertTrue(r.rec.createdFields?.scoreFields == false, "score fields requested")
        assertTrue(r.rec.facts?.home == null && r.rec.facts?.away == null, "scores not null")
    }

    @Test
    fun createFailureStaysInPreMatch() {
        val r = ControllerRig(scoreOn = true)
        r.rec.failCreate = true
        r.ctl.onButton()
        assertEquals(listOf("create"), r.rec.calls)
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && r.ctl.getPeriod() == 0, "left PreMatch after create failure")
        assertTrue(r.ctl.startFailed(), "startFailed not set")
        assertTrue(r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched")
        assertTrue(r.stateChanges == 0 && r.updates == 1, "callbacks wrong on failure")
        r.rec.failCreate = false
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PLAYING && !r.ctl.startFailed(), "retry did not start")
    }

    @Test
    fun pauseResumeByButton() {
        val r = ControllerRig(scoreOn = true)
        r.kickoff()
        for (i in 0 until 3) {
            r.time.advance(10000)
            r.ctl.onButton()
            assertTrue(r.ctl.getState() == Id.PAUSED && r.rec.started, "not Paused/started at $i")
            val before = r.rec.timerMs()
            r.time.advance(20000)
            assertEquals(before + 20000, r.rec.timerMs(), "timer did not run while paused")
            r.ctl.onButton()
            assertTrue(r.ctl.getState() == Id.PLAYING && r.rec.started, "not Playing/started at $i")
        }
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(90000L, r.ctl.clockMs())
        assertEquals(90000L, r.rec.timerMs())
        assertTrue(r.alr.sidelineOnCount == 3 && r.alr.sidelineOffCount == 3,
            "sideline cues on/off ${r.alr.sidelineOnCount}/${r.alr.sidelineOffCount} != 3/3")
        assertTrue(r.ctl.getPeriod() == 1 && r.gps.enabled, "period/GPS changed")
    }

    @Test
    fun resumeTap() {
        val r = ControllerRig(scoreOn = true)
        r.kickoff()
        r.ctl.onResumeTapped()
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(0, r.alr.sidelineOffCount, "sideline cue on a rejected tap")
        r.ctl.onButton()
        assertTrue(r.rec.started, "timer stopped in Paused")
        r.ctl.onResumeTapped()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.rec.started, "tap did not resume")
        assertEquals(kickoffCalls, r.rec.calls)
        assertTrue(r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 1,
            "sideline cues on/off ${r.alr.sidelineOnCount}/${r.alr.sidelineOffCount} != 1/1")
    }

    @Test
    fun stopTapThenButton() {
        val r = ControllerRig(scoreOn = true)
        r.kickoff()
        r.ctl.onStopTapped()
        assertEquals(Id.PLAYING, r.ctl.getState(), "Stop tap acted in Playing")
        r.time.advance(60000)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertEquals(Id.SUMMARY, r.ctl.getState())
        assertEquals(MatchState.EndReason.STOPPED, r.ctl.endReason())
        assertFalse(r.ctl.isLocked(), "lock not cleared in Summary")
        assertEquals(kickoffCalls + "stop", r.rec.calls)
        r.time.advance(15000)
        assertEquals(75000L, r.ctl.clockMs(), "clock stopped in Summary(STOPPED)")
        r.ctl.onButton()
        assertEquals(Id.SAVE_MENU, r.ctl.getState(), "button did not leave Summary")
        assertTrue(r.rec.count("discard") == 0 && r.rec.count("save") == 0, "save/discard called")
    }

    @Test
    fun summaryDone() {
        val r = ControllerRig(scoreOn = true)
        r.kickoff()
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertEquals(Id.SAVE_MENU, r.ctl.getState())
        val changes = r.stateChanges
        val n = r.rec.calls.size
        r.ctl.onButton()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.getState() == Id.SAVE_MENU && r.stateChanges == changes && r.rec.calls.size == n,
            "SaveMenu intents not no-ops")
    }

    @Test
    fun disallowedIntentsAreNoOps() {
        val r = ControllerRig(scoreOn = true)
        r.ctl.onResumeTapped()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertEquals(emptyList(), r.rec.calls)
        assertEquals(0, r.rec.updateFactsCount)
        assertTrue(r.ctl.getState() == Id.PRE_MATCH && r.ctl.getPeriod() == 0, "state changed")
        assertTrue(r.updates == 0 && r.stateChanges == 0 && r.gps.enableCalls == 0, "callbacks or GPS fired")
    }
}
