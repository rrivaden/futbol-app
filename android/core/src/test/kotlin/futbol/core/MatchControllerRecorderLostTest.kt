package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Examples for onRecorderLost() (design "Match_Journal and recovery", Requirement 4.9); the
// state-by-state cases are the recorder-lost.json vectors, Property 6 is task 4.8.
class MatchControllerRecorderLostTest {
    @Test
    fun preMatchIsANoOp() {
        val r = ControllerRig()
        val m = r.mark()
        r.ctl.onRecorderLost()
        assertEquals(Id.PRE_MATCH, r.ctl.getState())
        assertNull(r.ctl.endReason())
        assertEquals(0, r.ctl.lostCount())
        assertTrue(r.unchangedSince(m))
    }

    @Test
    fun playingTakesSummaryWithoutStopOrGpsCall() {
        val r = ControllerRig()
        r.ctl.onButton()
        r.run(30_000)
        val elapsed = r.ctl.lastMetrics().elapsedTimeMs
        val en = r.gps.enableCalls
        val dis = r.gps.disableCalls
        r.ctl.onRecorderLost()
        assertEquals(Id.SUMMARY, r.ctl.getState())
        assertEquals(EndReason.LOST, r.ctl.endReason())
        assertEquals(1, r.ctl.lostCount())
        assertFalse("stop" in r.rec.calls, "no stop() after the session is gone")
        assertEquals(en, r.gps.enableCalls)
        assertEquals(dis, r.gps.disableCalls)
        r.run(10_000)
        assertEquals(elapsed, r.ctl.summaryElapsedMs(), "Elapsed frozen from the last metrics read")
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        assertEquals(Id.SAVE_MENU, r.ctl.getState(), "Resume rejected while LOST")
        assertFalse(MatchState.allows(Id.SAVE_MENU, MatchState.Intent.RESUME, EndReason.LOST))
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(Id.PRE_MATCH, r.ctl.getState())
        assertNull(r.ctl.endReason())
        assertEquals(1, r.ctl.lostCount(), "lostCount is never reset")
    }

    @Test
    fun saveMenuKeepsStateAndFrozenElapsedAndCountsOnce() {
        val r = ControllerRig()
        r.ctl.onButton()
        r.run(20_000)
        r.ctl.onButton() // Paused
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        val frozen = r.ctl.summaryElapsedMs()
        r.ctl.onRecorderLost()
        r.ctl.onRecorderLost()
        assertEquals(Id.SAVE_MENU, r.ctl.getState())
        assertEquals(EndReason.LOST, r.ctl.endReason())
        assertEquals(frozen, r.ctl.summaryElapsedMs())
        assertEquals(1, r.ctl.lostCount(), "a repeat while LOST is ignored")
        assertTrue(r.ctl.onDiscardConfirmed())
        assertEquals(Id.PRE_MATCH, r.ctl.getState())
    }
}
