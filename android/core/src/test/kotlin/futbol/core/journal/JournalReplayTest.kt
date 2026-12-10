package futbol.core.journal

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import kotlinx.serialization.json.JsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Task 4.9: Match_Journal emission from the controller, restore(entries, now) and endRecovered()
// (design "Match_Journal and recovery").
class JournalReplayTest {
    private val min = 60_000L

    /** Ticks [ms] at 1 Hz, moving 3 m and reading HR 150 each second. */
    private fun ControllerRig.play(ms: Long) {
        var left = ms
        while (left > 0) {
            val step = if (left >= 1000L) 1000L else left
            time.advance(step)
            met.distanceM = (met.distanceM ?: 0.0) + 3.0
            met.hr = 150
            met.speedMps = 4.0
            ctl.tick()
            left -= step
        }
    }

    /** A fresh rig restored from [live]'s journal at the live time, with the same live metrics. */
    private fun restored(live: ControllerRig): ControllerRig {
        val r = ControllerRig(startMs = 1000L)
        r.time.now = live.time.now
        r.met.distanceM = live.met.distanceM
        r.met.hr = live.met.hr
        r.met.speedMps = live.met.speedMps
        r.journal.entries.addAll(live.journal.entries)
        assertTrue(r.ctl.restore(r.journal.readAll() ?: emptyList(), r.time.now), "restore refused")
        return r
    }

    /** Read model of [a] and [b] equal (open Period HR and speed excluded: documented loss). */
    private fun assertSameModel(a: ControllerRig, b: ControllerRig, cut: String) {
        val x = a.ctl
        val y = b.ctl
        assertEquals(x.getState(), y.getState(), "$cut state")
        assertEquals(x.getPeriod(), y.getPeriod(), "$cut period")
        assertEquals(x.endReason(), y.endReason(), "$cut endReason")
        assertEquals(x.clockMs(), y.clockMs(), "$cut clockMs")
        assertEquals(x.stoppageMs(), y.stoppageMs(), "$cut stoppageMs")
        assertEquals(x.halftimeMs(), y.halftimeMs(), "$cut halftimeMs")
        assertEquals(x.homeScore(), y.homeScore(), "$cut home")
        assertEquals(x.awayScore(), y.awayScore(), "$cut away")
        assertEquals(x.isLocked(), y.isLocked(), "$cut locked")
        assertEquals(x.numPeriods(), y.numPeriods(), "$cut numPeriods")
        assertEquals(x.etPlayed(), y.etPlayed(), "$cut etPlayed")
        assertEquals(x.breakKind(), y.breakKind(), "$cut breakKind")
        assertEquals(x.endHalfDue(), y.endHalfDue(), "$cut endHalfDue")
        assertEquals(x.shootoutKicks(), y.shootoutKicks(), "$cut kicks")
        assertEquals(x.periodTimes(), y.periodTimes(), "$cut periodTimes")
        assertEquals(x.kickoffNowMs(), y.kickoffNowMs(), "$cut kickoffNowMs")
        assertEquals(x.kickoffEpochMs(), y.kickoffEpochMs(), "$cut kickoffEpochMs")
        assertEquals(x.kickoffSettings(), y.kickoffSettings(), "$cut kickoffSettings")
        assertEquals(x.summaryEntryNowMs(), y.summaryEntryNowMs(), "$cut summaryEntryNowMs")
        assertEquals(x.totalPlayingMs(), y.totalPlayingMs(), "$cut totalPlayingMs")
        assertEquals(x.totalSidelineMs(), y.totalSidelineMs(), "$cut totalSidelineMs")
        if (x.getState() == Id.SUMMARY || x.getState() == Id.SAVE_MENU) {
            assertEquals(x.summaryElapsedMs(), y.summaryElapsedMs(), "$cut summaryElapsedMs")
        }
        val ps = x.periodStats()
        val qs = y.periodStats()
        assertEquals(ps.size, qs.size, "$cut periodStats size")
        val openLast = x.getState() == Id.PLAYING || x.getState() == Id.PAUSED ||
            (x.getState() == Id.SUMMARY && x.endReason() == EndReason.STOPPED)
        for (i in ps.indices) {
            if (openLast && i == ps.size - 1) {
                val p = ps[i].copy(avgHr = null, maxHr = null, maxSpeedMps = null)
                val q = qs[i].copy(avgHr = null, maxHr = null, maxSpeedMps = null)
                assertEquals(p, q, "$cut open period stats")
            } else {
                assertEquals(ps[i], qs[i], "$cut closed period ${i + 1} stats")
            }
        }
    }

    /** Restores at the cut, checks the model, then runs both 5 s and checks again. */
    private fun checkCut(live: ControllerRig, cut: String) {
        val r = restored(live)
        assertSameModel(live, r, cut)
        assertTrue(r.rec.calls.isEmpty(), "$cut: recorder lifecycle calls after restore ${r.rec.calls}")
        assertEquals(1, r.rec.updateFactsCount, "$cut: one updateFacts on reconcile")
        assertEquals(0, r.journal.appendCount, "$cut: append during replay")
        assertEquals(live.journal.entries, r.journal.entries, "$cut: journal changed by replay")
        assertEquals(0, r.alr.endOfHalfCount + r.alr.goalTickCount + r.alr.sidelineOnCount, "$cut: cue in replay")
        val periodOpen = live.ctl.getState() == Id.PLAYING || live.ctl.getState() == Id.PAUSED
        assertEquals(periodOpen, r.gps.enabled, "$cut: GPS after reconcile")
        // Work on copies of the live rig is not possible; advance the restored one alone and
        // compare the clock against the live clock read 5 s later.
        val liveClock = live.ctl.clockMs() + if (live.ctl.getState() == Id.PLAYING || live.ctl.getState() == Id.PAUSED) 5000L else 0L
        r.time.advance(5000)
        r.ctl.tick()
        assertEquals(liveClock, r.ctl.clockMs(), "$cut: clock 5 s after restore")
    }

    @Test
    fun restoreReproducesTheReadModelAtEachCutPoint() {
        val live = ControllerRig(scoreOn = true)
        live.ctl.applyHalfLength(20)
        live.ctl.onButton() // kickoff
        live.play(3 * min)
        live.ctl.onGoal(true)
        live.ctl.setLocked(true)
        live.play(1 * min)
        checkCut(live, "Playing")
        live.ctl.setLocked(false)
        live.ctl.onButton() // Sideline
        live.play(30_000)
        checkCut(live, "Paused")
        live.ctl.onResumeTapped()
        live.play(17 * min) // past the 20 min half: alert fires
        assertEquals(1, live.alr.endOfHalfCount)
        live.ctl.onEndHalfConfirmed()
        live.play(2 * min)
        checkCut(live, "Halftime")
        live.ctl.onButton() // Period 2
        live.ctl.onGoal(false)
        live.ctl.applyKnockout(true)
        live.play(21 * min)
        live.ctl.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, live.ctl.getState())
        live.play(30_000)
        checkCut(live, "Full time")
        live.ctl.onPenaltiesChosen()
        live.ctl.onKick(true, true)
        live.ctl.onKick(false, false)
        live.ctl.onKick(true, true)
        live.ctl.onUndoKick()
        live.ctl.onKick(true, false)
        checkCut(live, "Shootout")
        live.ctl.onEndShootoutConfirmed()
        live.play(10_000)
        checkCut(live, "Summary")
        live.ctl.onSummaryDone()
        checkCut(live, "Save menu")
    }

    @Test
    fun emissionOrderAndContentForAShortMatch() {
        val live = ControllerRig(scoreOn = true)
        live.ctl.applyHalfLength(1) // PreMatch: not journaled
        assertEquals(0, live.journal.appendCount)
        live.ctl.onButton()
        live.play(10_000)
        live.ctl.onGoal(true)
        live.ctl.onUndoGoal()
        live.ctl.onButton()
        live.ctl.onResumeTapped()
        live.ctl.setLocked(true)
        live.ctl.setLocked(false)
        live.ctl.applyPosition(2)
        live.ctl.applyMaxHr(190)
        live.play(60_000)
        live.ctl.onEndHalfConfirmed()
        live.ctl.onRecorderLost()
        val e = live.journal.entries
        assertEquals(
            listOf("button", "goal", "undoGoal", "button", "resumeTap", "lock", "lock", "setting", "setting", "endHalfConfirmed", "recorderLost"),
            e.map { it.op },
        )
        val k = e[0]
        assertEquals(1000L, k.t)
        assertEquals(live.ctl.kickoffEpochMs(), k.epochMs)
        val s = assertNotNull(k.settings)
        assertEquals(JsonPrimitive(1), s["halfLen"])
        assertEquals(JsonPrimitive(true), s["scoreOn"])
        assertEquals(JsonPrimitive(true), e[1].args["home"])
        assertEquals(11_000L, e[1].t)
        assertEquals(JsonPrimitive(true), e[5].args["on"])
        assertEquals(JsonPrimitive("position"), e[7].args["key"])
        assertEquals(JsonPrimitive(2), e[7].args["value"])
        assertEquals(JsonPrimitive("maxHr"), e[8].args["key"])
        val st = assertNotNull(e[9].stats)
        assertEquals(1, st.period)
        assertEquals(150, st.avgHr)
        assertEquals(live.ctl.periodStats()[0], st)
        assertNotNull(e[9].m?.distanceM)
        // Ticks are not journaled; t is monotonic.
        assertTrue(e.zipWithNext().all { (a, b) -> a.t <= b.t })
        // Rejected intents are not journaled.
        val n = e.size
        live.ctl.onResumeTapped()
        live.ctl.onGoal(true)
        assertEquals(n, live.journal.entries.size)
    }

    @Test
    fun noSecondEndOfHalfAlertAfterRestorePastTheHalfLength() {
        val live = ControllerRig()
        live.ctl.applyHalfLength(10)
        live.ctl.onButton()
        live.play(11 * min)
        assertEquals(1, live.alr.endOfHalfCount)
        live.ctl.onButton() // an entry after the alert
        val r = restored(live)
        r.time.advance(1000)
        r.ctl.tick()
        r.time.advance(1000)
        r.ctl.tick()
        assertEquals(0, r.alr.endOfHalfCount, "second end-of-half alert after restore")
        assertTrue(r.ctl.endHalfDue() || r.ctl.getState() == Id.PAUSED)

        // Restored before the half length, the alert still fires once when the clock crosses it.
        val live2 = ControllerRig()
        live2.ctl.applyHalfLength(10)
        live2.ctl.onButton()
        live2.play(9 * min)
        val r2 = restored(live2)
        r2.run(2 * min)
        assertEquals(1, r2.alr.endOfHalfCount)
    }

    @Test
    fun failingAppendIsLoggedOnceAndTheMatchContinues() {
        val live = ControllerRig(scoreOn = true)
        live.ctl.onButton()
        assertEquals(1, live.journal.entries.size)
        live.journal.failAppend = true
        live.ctl.onGoal(true)
        live.ctl.onGoal(true)
        live.ctl.onButton()
        assertEquals(1, live.logger.lines.count { it.startsWith("E/") && it.contains("journal") })
        assertEquals(2, live.journal.appendCount, "appends after the first failure")
        assertTrue(live.journal.entries.isEmpty(), "journal not cleared after the failure")
        assertEquals(2, live.ctl.homeScore())
        assertEquals(Id.PAUSED, live.ctl.getState())
        // The next kickoff journals again.
        live.journal.failAppend = false
        live.ctl.onStopTapped()
        live.ctl.onSummaryDone()
        assertTrue(live.ctl.onDiscardConfirmed())
        live.ctl.onButton()
        assertEquals(listOf("button"), live.journal.entries.map { it.op })
    }

    @Test
    fun coreClearsTheJournalOnSaveAndDiscard() {
        for (save in listOf(true, false)) {
            val live = ControllerRig()
            live.ctl.onButton()
            live.play(5000)
            live.ctl.onButton()
            live.ctl.onStopTapped()
            live.ctl.onSummaryDone()
            assertTrue(live.journal.entries.isNotEmpty())
            val ok = if (save) live.ctl.onSaveChosen() else live.ctl.onDiscardConfirmed()
            assertTrue(ok)
            assertTrue(live.journal.entries.isEmpty(), "journal kept after ${if (save) "save" else "discard"}")
            live.ctl.applyHalfLength(30) // PreMatch: not journaled
            assertTrue(live.journal.entries.isEmpty())
        }
        // A failed save keeps the journal.
        val f = ControllerRig()
        f.ctl.onButton()
        f.ctl.onButton()
        f.ctl.onStopTapped()
        f.ctl.onSummaryDone()
        f.rec.failSave = true
        assertFalse(f.ctl.onSaveChosen())
        assertTrue(f.journal.entries.isNotEmpty())
    }

    @Test
    fun recorderLostInPreMatchIsNotJournaled() {
        val live = ControllerRig()
        live.ctl.onRecorderLost()
        assertEquals(0, live.journal.appendCount)
    }

    @Test
    fun endRecoveredGivesStoppedOrLostAndClearsTheJournal() {
        val live = ControllerRig()
        live.ctl.onButton()
        live.play(2 * min)
        val r = restored(live)
        assertTrue(r.ctl.endRecovered())
        assertEquals(Id.SUMMARY, r.ctl.getState())
        assertEquals(EndReason.STOPPED, r.ctl.endReason())
        assertTrue(r.rec.calls.isEmpty(), "recorder lifecycle call in endRecovered: ${r.rec.calls}")
        assertTrue(r.journal.entries.isEmpty(), "journal not cleared")
        r.ctl.onSummaryDone()
        assertTrue(r.journal.entries.isEmpty(), "appended after endRecovered")

        val lost = ControllerRig()
        lost.ctl.onButton()
        lost.play(min)
        lost.ctl.onRecorderLost()
        val r2 = restored(lost)
        assertTrue(r2.ctl.restoredLost())
        assertEquals(EndReason.LOST, r2.ctl.endReason())
        assertTrue(r2.ctl.endRecovered())
        assertEquals(EndReason.LOST, r2.ctl.endReason())
        assertEquals(Id.SUMMARY, r2.ctl.getState())
        assertEquals(lost.ctl.summaryElapsedMs(), r2.ctl.summaryElapsedMs())
    }

    @Test
    fun restoreRaisesNoOverlayAgain() {
        // A decided Shootout, then the recorder lost: replay must not re-raise either overlay.
        val live = ControllerRig()
        live.ctl.applyHalfLength(1)
        live.ctl.applyKnockout(true)
        live.ctl.onButton()
        live.play(61_000)
        live.ctl.onEndHalfConfirmed()
        live.ctl.onButton() // Period 2
        live.play(61_000)
        live.ctl.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, live.ctl.getState())
        live.ctl.onPenaltiesChosen()
        repeat(3) { live.ctl.onKick(true, true); live.ctl.onKick(false, false) }
        assertEquals(1, live.ctl.decidedCount())
        live.ctl.onRecorderLost()
        assertEquals(1, live.ctl.lostCount())
        val r = restored(live)
        assertEquals(EndReason.LOST, r.ctl.endReason())
        assertEquals(0, r.ctl.decidedCount())
        assertEquals(0, r.ctl.lostCount())
        assertTrue(futbol.core.present.OverlayEvents().poll(r.ctl).isEmpty(), "overlay raised again after restore")
    }

    @Test
    fun restoreRefusesAJournalWithoutKickoff() {
        val r = ControllerRig()
        assertFalse(r.ctl.restore(emptyList(), 0L))
        assertFalse(r.ctl.restore(listOf(JournalEntry(5, "goal")), 5L))
        assertEquals(Id.PRE_MATCH, r.ctl.getState())
        assertNull(r.ctl.kickoffNowMs())
    }
}
