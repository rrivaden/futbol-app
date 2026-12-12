// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerLifecycleTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerLifecycleTest.mc: lifecycle intents (start, create
// failure, pause/resume by button and tap, Stop -> Summary(STOPPED), leaving Summary,
// disallowed intents being no-ops).
// Re-expressed: the Garmin log ["create", "setSessionFields", "start"] is the lifecycle log
// ["create", "start"] plus the session facts in `rec.facts` (halfLen, numPeriods, position,
// home, away).
final class MatchControllerLifecycleTests: XCTestCase {
    private lazy var kickoffCalls = ["create", "start"]



        func testStartFromPreMatch() {
        var r = ControllerRig(scoreOn: true)
        assertTrue(r.ctl.getState() == Id.preMatch && r.ctl.getPeriod() == 0, "initial state not PreMatch/0")
        r.ctl.onButton()
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(Id.playing, r.ctl.getState())
        assertEquals(1, r.ctl.getPeriod())
        assertTrue(r.rec.createdFields?.scoreFields == true, "score fields not requested")
        var f = r.rec.facts
        assertTrue(f != nil && f!.halfLen == 45 && f!.numPeriods == 2 && f!.position == 0, "session facts not 45/2/0: \(ks(f))")
        assertTrue(f != nil && f!.home == 0 && f!.away == 0, "score facts not 0-0")
        assertTrue(r.rec.started && r.gps.enabled, "recorder not started or GPS off")
        assertEquals(Int64(0), r.ctl.clockMs(), "clock not 0 at kickoff")
        assertTrue(r.ctl.endReason() == nil && !r.ctl.startFailed(), "stale flags")
        assertTrue(r.stateChanges == 1 && r.updates >= 1, "callbacks not fired")
        r.time.advance(5000)
        assertEquals(Int64(5000), r.ctl.clockMs(), "clock not running")
    }

        func testStartWithoutScore() {
        var r = ControllerRig(scoreOn: false)
        r.kickoff()
        assertTrue(r.rec.createdFields?.scoreFields == false, "score fields requested")
        assertTrue(r.rec.facts?.home == nil && r.rec.facts?.away == nil, "scores not nil")
    }

        func testCreateFailureStaysInPreMatch() {
        var r = ControllerRig(scoreOn: true)
        r.rec.failCreate = true
        r.ctl.onButton()
        assertEquals(["create"], r.rec.calls)
        assertTrue(r.ctl.getState() == Id.preMatch && r.ctl.getPeriod() == 0, "left PreMatch after create failure")
        assertTrue(r.ctl.startFailed(), "startFailed not set")
        assertTrue(r.gps.enableCalls == 0 && r.gps.disableCalls == 0, "GPS touched")
        assertTrue(r.stateChanges == 0 && r.updates == 1, "callbacks wrong on failure")
        r.rec.failCreate = false
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.playing && !r.ctl.startFailed(), "retry did not start")
    }

        func testPauseResumeByButton() {
        var r = ControllerRig(scoreOn: true)
        r.kickoff()
        for i in 0..<3 {
            r.time.advance(10000)
            r.ctl.onButton()
            assertTrue(r.ctl.getState() == Id.paused && r.rec.started, "not Paused/started at \(ks(i))")
            var before = r.rec.timerMs()
            r.time.advance(20000)
            assertEquals(before + 20000, r.rec.timerMs(), "timer did not run while paused")
            r.ctl.onButton()
            assertTrue(r.ctl.getState() == Id.playing && r.rec.started, "not Playing/started at \(ks(i))")
        }
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(Int64(90000), r.ctl.clockMs())
        assertEquals(Int64(90000), r.rec.timerMs())
        assertTrue(r.alr.sidelineOnCount == 3 && r.alr.sidelineOffCount == 3,
            "sideline cues on/off \(ks(r.alr.sidelineOnCount))/\(ks(r.alr.sidelineOffCount)) != 3/3")
        assertTrue(r.ctl.getPeriod() == 1 && r.gps.enabled, "period/GPS changed")
    }

        func testResumeTap() {
        var r = ControllerRig(scoreOn: true)
        r.kickoff()
        r.ctl.onResumeTapped()
        assertEquals(kickoffCalls, r.rec.calls)
        assertEquals(0, r.alr.sidelineOffCount, "sideline cue on a rejected tap")
        r.ctl.onButton()
        assertTrue(r.rec.started, "timer Paused.contains(stopped)")
        r.ctl.onResumeTapped()
        assertTrue(r.ctl.getState() == Id.playing && r.rec.started, "tap did not resume")
        assertEquals(kickoffCalls, r.rec.calls)
        assertTrue(r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 1,
            "sideline cues on/off \(ks(r.alr.sidelineOnCount))/\(ks(r.alr.sidelineOffCount)) != 1/1")
    }

        func testStopTapThenButton() {
        var r = ControllerRig(scoreOn: true)
        r.kickoff()
        r.ctl.onStopTapped()
        assertEquals(Id.playing, r.ctl.getState(), "Stop tap Playing.contains(acted)")
        r.time.advance(60000)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertEquals(Id.summary, r.ctl.getState())
        assertEquals(MatchState.EndReason.stopped, r.ctl.endReason())
        assertFalse(r.ctl.isLocked(), "lock not Summary.contains(cleared)")
        assertEquals(kickoffCalls + "stop", r.rec.calls)
        r.time.advance(15000)
        assertEquals(Int64(75000), r.ctl.clockMs(), "clock stopped in Summary(STOPPED)")
        r.ctl.onButton()
        assertEquals(Id.saveMenu, r.ctl.getState(), "button did not leave Summary")
        assertTrue(r.rec.count("discard") == 0 && r.rec.count("save") == 0, "save/discard called")
    }

        func testSummaryDone() {
        var r = ControllerRig(scoreOn: true)
        r.kickoff()
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertEquals(Id.saveMenu, r.ctl.getState())
        var changes = r.stateChanges
        var n = r.rec.calls.count
        r.ctl.onButton()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.getState() == Id.saveMenu && r.stateChanges == changes && r.rec.calls.count == n,
            "SaveMenu intents not no-ops")
    }

        func testDisallowedIntentsAreNoOps() {
        var r = ControllerRig(scoreOn: true)
        r.ctl.onResumeTapped()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertEquals([], r.rec.calls)
        assertEquals(0, r.rec.updateFactsCount)
        assertTrue(r.ctl.getState() == Id.preMatch && r.ctl.getPeriod() == 0, "state changed")
        assertTrue(r.updates == 0 && r.stateChanges == 0 && r.gps.enableCalls == 0, "callbacks or GPS fired")
    }
}

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func kickoff() {
        ctl.onButton()
        assertEquals(Id.playing, ctl.getState(), "kickoff")
    }
}
