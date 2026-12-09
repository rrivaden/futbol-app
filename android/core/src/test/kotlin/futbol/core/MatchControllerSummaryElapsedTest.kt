package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals

// Port of garmin/test/MatchControllerSummaryElapsedTest.mc: summaryElapsedMs() (Req 6.11) is
// frozen when the Match ends (last End Half, End Match), live again after Resume and frozen
// anew at the next end; Summary(STOPPED) is frozen at the Stop too (bugfix Req 2.8), although
// its Match Clock still runs.
class MatchControllerSummaryElapsedTest {
    private fun rig(): ControllerRig {
        val r = ControllerRig()
        r.ctl.applyNumPeriods(2)
        r.ctl.applyHalfLength(1)
        return r
    }

    /** Advance and tick, so snapshot() is fresh. */
    private fun ControllerRig.waitMs(ms: Long) {
        time.advance(ms)
        ctl.tick()
    }

    /** Kickoff, Period 1, halftime, Period 2 (60 s each), ending in Halftime when [toHalftime], else Summary(FINISHED). */
    private fun ControllerRig.play(toHalftime: Boolean) {
        ctl.onButton()
        waitMs(60000)
        ctl.onEndHalfConfirmed()
        waitMs(60000)
        if (toHalftime) return
        ctl.onButton()
        waitMs(60000)
        ctl.onEndHalfConfirmed()
    }

    @Test
    fun summaryElapsedFrozenAfterLastEndHalf() {
        val r = rig()
        r.play(false)
        val atEnd = r.rec.elapsedMs()
        assertEquals(Id.SUMMARY, r.ctl.getState(), "state")
        assertEquals(180000L, atEnd, "session elapsed at end")
        r.waitMs(5000)
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "Summary elapsed after 5 s")
        assertEquals(185000L, r.ctl.snapshot().elapsedTimeMs, "snapshot keeps counting")
        r.ctl.onSummaryDone()
        r.waitMs(7000)
        assertEquals(Id.SAVE_MENU, r.ctl.getState(), "state after done")
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "SaveMenu elapsed")
    }

    @Test
    fun summaryElapsedFrozenAfterEndMatch() {
        val r = rig()
        r.play(true)
        r.ctl.onEndMatchConfirmed()
        val atEnd = r.rec.elapsedMs()
        assertEquals(MatchState.EndReason.ENDED_AT_HALFTIME, r.ctl.endReason(), "end reason")
        r.waitMs(9000)
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "Summary elapsed after 9 s")
        // Resume -> Halftime: live again.
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.waitMs(1000)
        assertEquals(Id.HALFTIME, r.ctl.getState(), "state after resume")
        assertEquals(r.rec.elapsedMs(), r.ctl.summaryElapsedMs(), "live after resume")
    }

    @Test
    fun summaryElapsedResumeThenFreezesAgain() {
        val r = rig()
        r.play(false)
        val first = r.rec.elapsedMs()!!
        r.waitMs(4000)
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.waitMs(20000)
        assertEquals(Id.PLAYING, r.ctl.getState(), "state after resume")
        assertEquals(r.rec.elapsedMs(), r.ctl.summaryElapsedMs(), "live while playing")
        r.ctl.onEndHalfConfirmed()
        val second = r.rec.elapsedMs()
        assertEquals(first + 24000, second, "second end elapsed")
        r.waitMs(6000)
        assertEquals(second, r.ctl.summaryElapsedMs(), "frozen at the second end")
    }

    @Test
    fun summaryElapsedStoppedFrozen() {
        val r = rig()
        r.ctl.onButton()
        r.waitMs(30000)
        r.ctl.onButton() // Paused
        r.ctl.onStopTapped() // Summary(STOPPED)
        r.waitMs(1000)
        assertEquals(MatchState.EndReason.STOPPED, r.ctl.endReason(), "end reason")
        assertEquals(30000L, r.ctl.summaryElapsedMs(), "elapsed in Summary(STOPPED), frozen at the Stop")
        r.waitMs(5000)
        assertEquals(30000L, r.ctl.summaryElapsedMs(), "elapsed frozen 5 s later")
    }
}
