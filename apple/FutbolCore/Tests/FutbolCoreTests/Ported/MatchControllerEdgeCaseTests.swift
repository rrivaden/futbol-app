// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerEdgeCaseTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id
private typealias Intent = MatchState.Intent


// Port of garmin/test/MatchControllerEdgeCaseTest.mc: retries after failures, exit in every
// in-match state, and a table-driven check that every intent MatchState.allows rejects is a
// no-op. Re-expressed: Garmin call logs drop the field calls (setLapFields, setSessionFields,
// setKnockoutFields; Kotlin logs lifecycle calls only); `closedLaps` [period, stoppageSec]
// becomes `factsAtLapClose`; `rec.halfLen/home/lapPeriod` become `rec.facts`; the no-op
// snapshot counts updateFacts calls next to lifecycle calls.
final class MatchControllerEdgeCaseTests: XCTestCase {


    private lazy var rig = { [self] () in ControllerRig(scoreOn: true) }

    /** 0 PreMatch, 1 Playing, 2 Paused, 3 Halftime, 4 Summary(STOPPED), 5 SaveMenu(STOPPED), 6 Summary(FINISHED), 7 SaveMenu(FINISHED). */








    /** Everything an intent could change, for "no-op" comparisons. */
    private func snap(_ r: ControllerRig) -> [Any?] { return [
        r.ctl.getState(), r.ctl.getPeriod(), r.ctl.clockMs(), r.ctl.endReason(), r.ctl.isLocked(), r.ctl.homeScore(),
        r.rec.calls.count, r.rec.updateFactsCount, r.gps.enableCalls + r.gps.disableCalls,
        r.alr.endOfHalfCount + r.alr.goalTickCount, r.updates, r.stateChanges,
    ] }

    private func cleanPreMatch(_ r: ControllerRig) -> Bool { return r.ctl.getState() == Id.preMatch && r.ctl.getPeriod() == 0 && r.ctl.clockMs() == Int64(0) &&
            r.ctl.endReason() == nil && !r.ctl.isLocked() && r.ctl.totalPlayingMs() == nil &&
            r.ctl.periodStats().isEmpty && r.ctl.score() == nil && !r.gps.enabled }

        func testCreateFailureThenRetry() {
        var r = rig()
        r.rec.failCreate = true
        r.ctl.onButton()
        r.time.advance(30000)
        r.ctl.onButton()
        assertEquals(["create", "create"], r.rec.calls)
        assertTrue(r.ctl.startFailed() && cleanPreMatch(r), "not clean PreMatch")
        assertTrue(r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched")
        assertNull(r.rec.facts, "session facts written")
        assertEquals(0, r.stateChanges, "state change callback fired")

        r.rec.failCreate = false
        r.time.advance(30000)
        r.ctl.onButton()
        assertEquals(["create", "start"], r.callsFrom(2))
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.getPeriod() == 1 && !r.ctl.startFailed(), "retry not Playing Period 1")
        assertTrue(r.ctl.clockMs() == Int64(0) && r.gps.enabled && r.rec.started, "retry kickoff")
        assertTrue(r.ctl.periodStats().count == 1 && r.ctl.homeScore() == 0, "retry stats/score not fresh")
        r.time.advance(5000)
        assertEquals(Int64(5000), r.ctl.clockMs())
        assertEquals(Int64(5000), r.ctl.periodPlayingMs())
    }

        func testSaveFailureThenDiscard() {
        var r = rig()
        assertTrue(r.toSaveMenuStopped())
        r.rec.failSave = true
        var changes = r.stateChanges
        assertFalse(r.ctl.onSaveChosen(), "save failure returned true")
        assertTrue(
            r.ctl.getState() == Id.saveMenu && r.stateChanges == changes &&
                r.ctl.endReason() == MatchState.EndReason.stopped && r.ctl.getPeriod() == 1 && r.ctl.homeScore() == 1,
            "match not kept after save failure",
        )
        assertTrue(r.gps.enabled && r.gps.disableCalls == 0 && r.rec.isRecording(), "GPS off or Session gone")
        var n = r.rec.calls.count
        assertTrue(r.ctl.onDiscardConfirmed(), "discard after save failure failed")
        assertEquals(["discard"], r.callsFrom(n))
        assertTrue(cleanPreMatch(r) && r.rec.discarded && !r.rec.saved && r.rec.factsAtLapClose.isEmpty, "discard wrong")
    }

        func testDiscardFailureThenSave() {
        var r = rig()
        assertTrue(r.toSaveMenuStopped())
        r.rec.failDiscard = true
        assertFalse(r.ctl.onDiscardConfirmed(), "discard failure returned true")
        assertTrue(r.ctl.getState() == Id.saveMenu && r.gps.enabled && r.rec.isRecording() && !r.rec.discarded)
        var n = r.rec.calls.count
        assertTrue(r.ctl.onSaveChosen(), "save after discard failure failed")
        assertEquals(["save"], r.callsFrom(n))
        assertTrue(cleanPreMatch(r) && r.rec.saved && r.rec.factsAtLapClose.count == 1 && r.rec.facts?.home == 1, "save wrong")
    }

        func testResumeAfterSaveFailure() {
        var r = rig()
        r.ctl.applyNumPeriods(1)
        r.ctl.onButton()
        r.time.advance(45 * Int64(60000))
        r.ctl.onEndHalfConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.getState() == Id.saveMenu && r.ctl.endReason() == MatchState.EndReason.finished)
        r.rec.failSave = true
        assertFalse(r.ctl.onSaveChosen())
        r.rec.failSave = false
        var n = r.rec.calls.count
        r.ctl.onResumeChosen()
        assertEquals(["start"], r.callsFrom(n))
        assertTrue(
            r.ctl.getState() == Id.playing && r.ctl.getPeriod() == 1 && r.ctl.endReason() == nil &&
                r.ctl.clockMs() == 45 * Int64(60000),
            "resume after save failure",
        )
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen(), "final save failed")
        var laps = r.rec.factsAtLapClose
        assertTrue(laps.count == 1 && laps[0]?.period == 1 && laps[0]?.stoppageSec == 60, "laps \(ks(laps))")
        assertTrue(cleanPreMatch(r))
    }

        func testUndoEmptyNoGoals() {
        var r = rig()
        r.ctl.onButton()
        var s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "empty Playing.contains(undo)")
        r.ctl.onButton()
        s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "empty Paused.contains(undo)")
        r.ctl.onButton()
        r.ctl.onGoal(false)
        r.ctl.setLocked(true)
        assertTrue(r.ctl.onUndoGoal() && r.ctl.awayScore() == 0, "locked undo refused")
        s = snap(r)
        assertTrue(!r.ctl.onUndoGoal() && s == snap(r), "undo past last goal")
        assertTrue(r.rec.facts?.home == 0 && r.rec.facts?.away == 0, "facts not 0-0")
    }

        func testEndHalfNoOpInHalftime() {
        var r = rig()
        r.toSetup(3)
        r.time.advance(120000)
        var s = snap(r)
        r.ctl.onEndHalfConfirmed()
        assertEquals(s, snap(r), "End Half Halftime.contains(acted)")
        r.ctl.setLocked(true)
        s = snap(r)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onEndHalfConfirmed()
        assertEquals(s, snap(r), "End Half locked.contains(acted) Halftime")
        assertTrue(
            r.ctl.halftimeMs() == Int64(120000) && r.ctl.periodStats().count == 1 && r.rec.factsAtLapClose.isEmpty &&
                r.rec.count("addLap") == 0,
            "halftime/records changed",
        )
    }

        func testAppExitSavesFromEveryMatchState() {
        for k in [2, 4, 7] {
            var r = rig()
            r.toSetup(k)
            var n = r.rec.calls.count
            r.ctl.onAppExit()
            assertEquals(["stop", "save"], r.callsFrom(n), "setup \(ks(k))")
            assertTrue(r.rec.saved && r.rec.factsAtLapClose.count == 1 && r.rec.facts?.period == 1, "setup \(ks(k)): not saved with one lap")
            assertTrue(cleanPreMatch(r), "setup \(ks(k)): not clean PreMatch")
        }
    }

        func testAppExitInHalftimeSavesOneLap() {
        var r = rig()
        r.ctl.onButton()
        r.time.advance(46 * Int64(60000))
        r.ctl.onEndHalfConfirmed()
        var timerAtEndHalf = r.rec.timerMs()
        r.time.advance(300000)
        var timer = r.rec.timerMs()
        var n = r.rec.calls.count
        r.ctl.onAppExit()
        assertEquals(["stop", "save"], r.callsFrom(n))
        var laps = r.rec.factsAtLapClose
        assertTrue(laps.count == 1 && laps[0]?.period == 1 && laps[0]?.stoppageSec == 60, "laps \(ks(laps))")
        assertEquals(0, r.rec.count("addLap"))
        assertEquals(timerAtEndHalf + 300000, timer, "Halftime timer time")
        r.time.advance(60000)
        assertEquals(timer, r.rec.timerMs(), "timer ran after the exit stop()")
        assertTrue(r.rec.saved && cleanPreMatch(r))
    }

        func testAppExitSaveFailure() {
        var r = rig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.rec.failSave = true
        r.ctl.onAppExit()
        assertTrue(!r.rec.saved && r.rec.count("save") == 1, "save not attempted once")
        assertTrue(cleanPreMatch(r) && r.gps.disableCalls == 1, "not clean PreMatch with GPS off")
        assertTrue(r.logger.lines.contains("E/MatchController: save on exit failed"), "error not logged")
        r.rec.failSave = false
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.getPeriod() == 1, "new Match did not start")
    }

        func testAppExitTwice() {
        var r = rig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.ctl.onAppExit()
        var n = r.rec.calls.count
        var updates = r.updates
        r.ctl.onAppExit()
        assertTrue(r.rec.calls.count == n && r.rec.count("save") == 1, "second exit saved again")
        assertTrue(cleanPreMatch(r) && r.gps.disableCalls == 2 && r.updates == updates, "second exit changed state")
    }

        func testDisallowedIntentTable() {
        for k in SETUP_STATES.indices {
            var r = rig()
            r.toSetup(k)
            assertEquals(SETUP_STATES[k], r.ctl.getState(), "setup \(ks(k)) not reached")
            var s = snap(r)
            var rejected = 0
            for i in ALL_INTENTS {
                if MatchState.allows(SETUP_STATES[k], i) { continue }
                rejected += 1
                r.apply(i)
                assertEquals(s, snap(r), "setup \(ks(k)): intent \(ks(i)) acted")
            }
            assertTrue(rejected > 0, "setup \(ks(k)): nothing rejected")
        }
    }

        func testPausedTapsWhileLocked() {
        var r = rig()
        r.toSetup(2)
        r.ctl.setLocked(true)
        var s = snap(r)
        r.ctl.onResumeTapped()
        r.ctl.onStopTapped()
        assertEquals(s, snap(r), "tap acted while locked")
        var n = r.rec.calls.count
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.isLocked(), "button blocked by lock")
        assertEquals([], r.callsFrom(n))
        r.ctl.onButton()
        r.ctl.setLocked(false)
        r.ctl.onResumeTapped()
        assertEquals(Id.playing, r.ctl.getState(), "Resume tap failed unlocked")
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertTrue(r.ctl.getState() == Id.summary && r.ctl.endReason() == MatchState.EndReason.stopped, "Stop tap failed unlocked")
    }

        func testEndHalfFromPausedWhileLocked() {
        var r = rig()
        r.toSetup(2)
        r.ctl.setLocked(true)
        var n = r.rec.calls.count
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.halftime && r.ctl.isLocked(), "not locked Halftime")
        assertEquals([], r.callsFrom(n)) // Garmin: ["setLapFields"]
        assertEquals(1, r.rec.facts?.period)
        assertFalse(r.gps.enabled, "GPS Halftime.contains(on)")
        r.ctl.onButton()
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.paused && r.ctl.isLocked(), "not locked Period.contains(Paused) 2")
        r.ctl.onEndHalfConfirmed()
        assertTrue(
            r.ctl.getState() == Id.summary && r.ctl.endReason() == MatchState.EndReason.finished && !r.ctl.isLocked(),
            "not unlocked Summary(FINISHED)",
        )
    }
}

// Hoisted from the Kotlin companion object.

private let SETUP_STATES = [Id.preMatch, Id.playing, Id.paused, Id.halftime, Id.summary, Id.saveMenu, Id.summary, Id.saveMenu]
private let ALL_INTENTS = [
    Intent.button, Intent.resumeTap, Intent.stopTap, Intent.endHalf, Intent.summaryDone, Intent.save,
    Intent.discard, Intent.resume, Intent.goal, Intent.undo, Intent.endMatch,
]

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func toSetup(_ k: Int) {
        if k == 0 { return }
        if k >= 6 { ctl.applyNumPeriods(1) }
        ctl.onButton()
        time.advance(60000)
        if k == 2 || k == 4 || k == 5 { ctl.onButton() }
        if k == 3 || k >= 6 { ctl.onEndHalfConfirmed() }
        if k == 4 || k == 5 { ctl.onStopTapped() }
        if k == 5 || k == 7 { ctl.onSummaryDone() }
    }
}
extension ControllerRig {
    fileprivate func apply(_ i: Intent) {
        switch i {
            case Intent.button:
                ctl.onButton()
            case Intent.resumeTap:
                ctl.onResumeTapped()
            case Intent.stopTap:
                ctl.onStopTapped()
            case Intent.endHalf:
                ctl.onEndHalfConfirmed()
            case Intent.summaryDone:
                ctl.onSummaryDone()
            case Intent.save:
                ctl.onSaveChosen()
            case Intent.discard:
                ctl.onDiscardConfirmed()
            case Intent.resume:
                ctl.onResumeChosen()
            case Intent.goal:
                ctl.onGoal(true)
            case Intent.undo:
                ctl.onUndoGoal()
            case Intent.endMatch:
                ctl.onEndMatchConfirmed()
            default:
                break
        }
    }
}
extension ControllerRig {
    fileprivate func toSaveMenuStopped() -> Bool {
        ctl.onButton()
        ctl.onGoal(true)
        time.advance(60000)
        ctl.onButton()
        ctl.onStopTapped()
        ctl.onSummaryDone()
        return ctl.getState() == Id.saveMenu && ctl.endReason() == MatchState.EndReason.stopped
    }
}
extension ControllerRig {
    fileprivate func callsFrom(_ from: Int) -> [String] { return rec.calls.subList(from, rec.calls.count).toList() }
}
