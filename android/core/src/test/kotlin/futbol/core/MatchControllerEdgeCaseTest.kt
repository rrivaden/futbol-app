package futbol.core

import futbol.core.MatchState.Id
import futbol.core.MatchState.Intent
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/MatchControllerEdgeCaseTest.mc: retries after failures, exit in every
// in-match state, and a table-driven check that every intent MatchState.allows rejects is a
// no-op. Re-expressed: Garmin call logs drop the field calls (setLapFields, setSessionFields,
// setKnockoutFields; Kotlin logs lifecycle calls only); `closedLaps` [period, stoppageSec]
// becomes `factsAtLapClose`; `rec.halfLen/home/lapPeriod` become `rec.facts`; the no-op
// snapshot counts updateFacts calls next to lifecycle calls.
class MatchControllerEdgeCaseTest {
    private companion object {
        val SETUP_STATES = listOf(Id.PRE_MATCH, Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.SUMMARY, Id.SAVE_MENU, Id.SUMMARY, Id.SAVE_MENU)
        val ALL_INTENTS = listOf(
            Intent.BUTTON, Intent.RESUME_TAP, Intent.STOP_TAP, Intent.END_HALF, Intent.SUMMARY_DONE, Intent.SAVE,
            Intent.DISCARD, Intent.RESUME, Intent.GOAL, Intent.UNDO, Intent.END_MATCH,
        )
    }

    private fun rig() = ControllerRig(scoreOn = true)

    /** 0 PreMatch, 1 Playing, 2 Paused, 3 Halftime, 4 Summary(STOPPED), 5 SaveMenu(STOPPED), 6 Summary(FINISHED), 7 SaveMenu(FINISHED). */
    private fun ControllerRig.toSetup(k: Int) {
        if (k == 0) return
        if (k >= 6) ctl.applyNumPeriods(1)
        ctl.onButton()
        time.advance(60000)
        if (k == 2 || k == 4 || k == 5) ctl.onButton()
        if (k == 3 || k >= 6) ctl.onEndHalfConfirmed()
        if (k == 4 || k == 5) ctl.onStopTapped()
        if (k == 5 || k == 7) ctl.onSummaryDone()
    }

    private fun ControllerRig.apply(i: Intent) {
        when (i) {
            Intent.BUTTON -> ctl.onButton()
            Intent.RESUME_TAP -> ctl.onResumeTapped()
            Intent.STOP_TAP -> ctl.onStopTapped()
            Intent.END_HALF -> ctl.onEndHalfConfirmed()
            Intent.SUMMARY_DONE -> ctl.onSummaryDone()
            Intent.SAVE -> ctl.onSaveChosen()
            Intent.DISCARD -> ctl.onDiscardConfirmed()
            Intent.RESUME -> ctl.onResumeChosen()
            Intent.GOAL -> ctl.onGoal(true)
            Intent.UNDO -> ctl.onUndoGoal()
            Intent.END_MATCH -> ctl.onEndMatchConfirmed()
            else -> {}
        }
    }

    private fun ControllerRig.toSaveMenuStopped(): Boolean {
        ctl.onButton()
        ctl.onGoal(true)
        time.advance(60000)
        ctl.onButton()
        ctl.onStopTapped()
        ctl.onSummaryDone()
        return ctl.getState() == Id.SAVE_MENU && ctl.endReason() == MatchState.EndReason.STOPPED
    }

    private fun ControllerRig.callsFrom(from: Int): List<String> = rec.calls.subList(from, rec.calls.size).toList()

    /** Everything an intent could change, for "no-op" comparisons. */
    private fun snap(r: ControllerRig): List<Any?> = listOf(
        r.ctl.getState(), r.ctl.getPeriod(), r.ctl.clockMs(), r.ctl.endReason(), r.ctl.isLocked(), r.ctl.homeScore(),
        r.rec.calls.size, r.rec.updateFactsCount, r.gps.enableCalls + r.gps.disableCalls,
        r.alr.endOfHalfCount + r.alr.goalTickCount, r.updates, r.stateChanges,
    )

    private fun cleanPreMatch(r: ControllerRig): Boolean =
        r.ctl.getState() == Id.PRE_MATCH && r.ctl.getPeriod() == 0 && r.ctl.clockMs() == 0L &&
            r.ctl.endReason() == null && !r.ctl.isLocked() && r.ctl.totalPlayingMs() == null &&
            r.ctl.periodStats().isEmpty() && r.ctl.score() == null && !r.gps.enabled

    @Test
    fun createFailureThenRetry() {
        val r = rig()
        r.rec.failCreate = true
        r.ctl.onButton()
        r.time.advance(30000)
        r.ctl.onButton()
        assertEquals(listOf("create", "create"), r.rec.calls)
        assertTrue(r.ctl.startFailed() && cleanPreMatch(r), "not clean PreMatch")
        assertTrue(r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched")
        assertNull(r.rec.facts, "session facts written")
        assertEquals(0, r.stateChanges, "state change callback fired")

        r.rec.failCreate = false
        r.time.advance(30000)
        r.ctl.onButton()
        assertEquals(listOf("create", "start"), r.callsFrom(2))
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.getPeriod() == 1 && !r.ctl.startFailed(), "retry not Playing Period 1")
        assertTrue(r.ctl.clockMs() == 0L && r.gps.enabled && r.rec.started, "retry kickoff")
        assertTrue(r.ctl.periodStats().size == 1 && r.ctl.homeScore() == 0, "retry stats/score not fresh")
        r.time.advance(5000)
        assertEquals(5000L, r.ctl.clockMs())
        assertEquals(5000L, r.ctl.periodPlayingMs())
    }

    @Test
    fun saveFailureThenDiscard() {
        val r = rig()
        assertTrue(r.toSaveMenuStopped())
        r.rec.failSave = true
        val changes = r.stateChanges
        assertFalse(r.ctl.onSaveChosen(), "save failure returned true")
        assertTrue(
            r.ctl.getState() == Id.SAVE_MENU && r.stateChanges == changes &&
                r.ctl.endReason() == MatchState.EndReason.STOPPED && r.ctl.getPeriod() == 1 && r.ctl.homeScore() == 1,
            "match not kept after save failure",
        )
        assertTrue(r.gps.enabled && r.gps.disableCalls == 0 && r.rec.isRecording(), "GPS off or Session gone")
        val n = r.rec.calls.size
        assertTrue(r.ctl.onDiscardConfirmed(), "discard after save failure failed")
        assertEquals(listOf("discard"), r.callsFrom(n))
        assertTrue(cleanPreMatch(r) && r.rec.discarded && !r.rec.saved && r.rec.factsAtLapClose.isEmpty(), "discard wrong")
    }

    @Test
    fun discardFailureThenSave() {
        val r = rig()
        assertTrue(r.toSaveMenuStopped())
        r.rec.failDiscard = true
        assertFalse(r.ctl.onDiscardConfirmed(), "discard failure returned true")
        assertTrue(r.ctl.getState() == Id.SAVE_MENU && r.gps.enabled && r.rec.isRecording() && !r.rec.discarded)
        val n = r.rec.calls.size
        assertTrue(r.ctl.onSaveChosen(), "save after discard failure failed")
        assertEquals(listOf("save"), r.callsFrom(n))
        assertTrue(cleanPreMatch(r) && r.rec.saved && r.rec.factsAtLapClose.size == 1 && r.rec.facts?.home == 1, "save wrong")
    }

    @Test
    fun resumeAfterSaveFailure() {
        val r = rig()
        r.ctl.applyNumPeriods(1)
        r.ctl.onButton()
        r.time.advance(45 * 60000L)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.getState() == Id.SAVE_MENU && r.ctl.endReason() == MatchState.EndReason.FINISHED)
        r.rec.failSave = true
        assertFalse(r.ctl.onSaveChosen())
        r.rec.failSave = false
        val n = r.rec.calls.size
        r.ctl.onResumeChosen()
        assertEquals(listOf("start"), r.callsFrom(n))
        assertTrue(
            r.ctl.getState() == Id.PLAYING && r.ctl.getPeriod() == 1 && r.ctl.endReason() == null &&
                r.ctl.clockMs() == 45 * 60000L,
            "resume after save failure",
        )
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen(), "final save failed")
        val laps = r.rec.factsAtLapClose
        assertTrue(laps.size == 1 && laps[0]?.period == 1 && laps[0]?.stoppageSec == 60, "laps $laps")
        assertTrue(cleanPreMatch(r))
    }

    @Test
    fun undoEmptyNoGoals() {
        val r = rig()
        r.ctl.onButton()
        var s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "empty undo in Playing")
        r.ctl.onButton()
        s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "empty undo in Paused")
        r.ctl.onButton()
        r.ctl.onGoal(false)
        r.ctl.setLocked(true)
        assertTrue(r.ctl.onUndoGoal() && r.ctl.awayScore() == 0, "locked undo refused")
        s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "undo past last goal")
        assertTrue(r.rec.facts?.home == 0 && r.rec.facts?.away == 0, "facts not 0-0")
    }

    @Test
    fun endHalfNoOpInHalftime() {
        val r = rig()
        r.toSetup(3)
        r.time.advance(120000)
        var s = snap(r)
        r.ctl.onEndHalfConfirmed()
        assertEquals(s, snap(r), "End Half acted in Halftime")
        r.ctl.setLocked(true)
        s = snap(r)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onEndHalfConfirmed()
        assertEquals(s, snap(r), "End Half acted in locked Halftime")
        assertTrue(
            r.ctl.halftimeMs() == 120000L && r.ctl.periodStats().size == 1 && r.rec.factsAtLapClose.isEmpty() &&
                r.rec.count("addLap") == 0,
            "halftime/records changed",
        )
    }

    @Test
    fun appExitSavesFromEveryMatchState() {
        for (k in listOf(2, 4, 7)) {
            val r = rig()
            r.toSetup(k)
            val n = r.rec.calls.size
            r.ctl.onAppExit()
            assertEquals(listOf("stop", "save"), r.callsFrom(n), "setup $k")
            assertTrue(r.rec.saved && r.rec.factsAtLapClose.size == 1 && r.rec.facts?.period == 1, "setup $k: not saved with one lap")
            assertTrue(cleanPreMatch(r), "setup $k: not clean PreMatch")
        }
    }

    @Test
    fun appExitInHalftimeSavesOneLap() {
        val r = rig()
        r.ctl.onButton()
        r.time.advance(46 * 60000L)
        r.ctl.onEndHalfConfirmed()
        val timerAtEndHalf = r.rec.timerMs()
        r.time.advance(300000)
        val timer = r.rec.timerMs()
        val n = r.rec.calls.size
        r.ctl.onAppExit()
        assertEquals(listOf("stop", "save"), r.callsFrom(n))
        val laps = r.rec.factsAtLapClose
        assertTrue(laps.size == 1 && laps[0]?.period == 1 && laps[0]?.stoppageSec == 60, "laps $laps")
        assertEquals(0, r.rec.count("addLap"))
        assertEquals(timerAtEndHalf + 300000, timer, "Halftime timer time")
        r.time.advance(60000)
        assertEquals(timer, r.rec.timerMs(), "timer ran after the exit stop()")
        assertTrue(r.rec.saved && cleanPreMatch(r))
    }

    @Test
    fun appExitSaveFailure() {
        val r = rig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.rec.failSave = true
        r.ctl.onAppExit()
        assertTrue(!r.rec.saved && r.rec.count("save") == 1, "save not attempted once")
        assertTrue(cleanPreMatch(r) && r.gps.disableCalls == 1, "not clean PreMatch with GPS off")
        assertTrue(r.logger.lines.contains("E/MatchController: save on exit failed"), "error not logged")
        r.rec.failSave = false
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.getPeriod() == 1, "new Match did not start")
    }

    @Test
    fun appExitTwice() {
        val r = rig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.ctl.onAppExit()
        val n = r.rec.calls.size
        val updates = r.updates
        r.ctl.onAppExit()
        assertTrue(r.rec.calls.size == n && r.rec.count("save") == 1, "second exit saved again")
        assertTrue(cleanPreMatch(r) && r.gps.disableCalls == 2 && r.updates == updates, "second exit changed state")
    }

    @Test
    fun disallowedIntentTable() {
        for (k in SETUP_STATES.indices) {
            val r = rig()
            r.toSetup(k)
            assertEquals(SETUP_STATES[k], r.ctl.getState(), "setup $k not reached")
            val s = snap(r)
            var rejected = 0
            for (i in ALL_INTENTS) {
                if (MatchState.allows(SETUP_STATES[k], i)) continue
                rejected++
                r.apply(i)
                assertEquals(s, snap(r), "setup $k: intent $i acted")
            }
            assertTrue(rejected > 0, "setup $k: nothing rejected")
        }
    }

    @Test
    fun pausedTapsWhileLocked() {
        val r = rig()
        r.toSetup(2)
        r.ctl.setLocked(true)
        val s = snap(r)
        r.ctl.onResumeTapped()
        r.ctl.onStopTapped()
        assertEquals(s, snap(r), "tap acted while locked")
        val n = r.rec.calls.size
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PLAYING && r.ctl.isLocked(), "button blocked by lock")
        assertEquals(emptyList(), r.callsFrom(n))
        r.ctl.onButton()
        r.ctl.setLocked(false)
        r.ctl.onResumeTapped()
        assertEquals(Id.PLAYING, r.ctl.getState(), "Resume tap failed unlocked")
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertTrue(r.ctl.getState() == Id.SUMMARY && r.ctl.endReason() == MatchState.EndReason.STOPPED, "Stop tap failed unlocked")
    }

    @Test
    fun endHalfFromPausedWhileLocked() {
        val r = rig()
        r.toSetup(2)
        r.ctl.setLocked(true)
        val n = r.rec.calls.size
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.HALFTIME && r.ctl.isLocked(), "not locked Halftime")
        assertEquals(emptyList(), r.callsFrom(n)) // Garmin: ["setLapFields"]
        assertEquals(1, r.rec.facts?.period)
        assertFalse(r.gps.enabled, "GPS on in Halftime")
        r.ctl.onButton()
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.PAUSED && r.ctl.isLocked(), "not locked Paused in Period 2")
        r.ctl.onEndHalfConfirmed()
        assertTrue(
            r.ctl.getState() == Id.SUMMARY && r.ctl.endReason() == MatchState.EndReason.FINISHED && !r.ctl.isLocked(),
            "not unlocked Summary(FINISHED)",
        )
    }
}
