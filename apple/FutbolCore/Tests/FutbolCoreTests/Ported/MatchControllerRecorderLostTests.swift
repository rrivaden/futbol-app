// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerRecorderLostTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Examples for onRecorderLost() (design "Match_Journal and recovery", Requirement 4.9); the
// state-by-state cases are the recorder-lost.json vectors, Property 6 is task 4.8.
final class MatchControllerRecorderLostTests: XCTestCase {
        func testPreMatchIsANoOp() {
        var r = ControllerRig()
        var m = r.mark()
        r.ctl.onRecorderLost()
        assertEquals(Id.preMatch, r.ctl.getState())
        assertNull(r.ctl.endReason())
        assertEquals(0, r.ctl.lostCount())
        assertTrue(r.unchangedSince(m))
    }

        func testPlayingTakesSummaryWithoutStopOrGpsCall() {
        var r = ControllerRig()
        r.ctl.onButton()
        r.run(30_000)
        var elapsed = r.ctl.lastMetrics().elapsedTimeMs
        var en = r.gps.enableCalls
        var dis = r.gps.disableCalls
        r.ctl.onRecorderLost()
        assertEquals(Id.summary, r.ctl.getState())
        assertEquals(EndReason.lost, r.ctl.endReason())
        assertEquals(1, r.ctl.lostCount())
        assertFalse(r.rec.calls.contains("stop"), "no stop() after the session is gone")
        assertEquals(en, r.gps.enableCalls)
        assertEquals(dis, r.gps.disableCalls)
        r.run(10_000)
        assertEquals(elapsed, r.ctl.summaryElapsedMs(), "Elapsed frozen from the last metrics read")
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        assertEquals(Id.saveMenu, r.ctl.getState(), "Resume rejected while LOST")
        assertFalse(MatchState.allows(Id.saveMenu, MatchState.Intent.resume, EndReason.lost))
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(Id.preMatch, r.ctl.getState())
        assertNull(r.ctl.endReason())
        assertEquals(1, r.ctl.lostCount(), "lostCount is never reset")
    }

        func testSaveMenuKeepsStateAndFrozenElapsedAndCountsOnce() {
        var r = ControllerRig()
        r.ctl.onButton()
        r.run(20_000)
        r.ctl.onButton() // Paused
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        var frozen = r.ctl.summaryElapsedMs()
        r.ctl.onRecorderLost()
        r.ctl.onRecorderLost()
        assertEquals(Id.saveMenu, r.ctl.getState())
        assertEquals(EndReason.lost, r.ctl.endReason())
        assertEquals(frozen, r.ctl.summaryElapsedMs())
        assertEquals(1, r.ctl.lostCount(), "a repeat while LOST is ignored")
        assertTrue(r.ctl.onDiscardConfirmed())
        assertEquals(Id.preMatch, r.ctl.getState())
    }
}
