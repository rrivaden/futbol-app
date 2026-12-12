// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerSummaryElapsedTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerSummaryElapsedTest.mc: summaryElapsedMs() (Req 6.11) is
// frozen when the Match ends (last End Half, End Match), live again after Resume and frozen
// anew at the next end; Summary(STOPPED) is frozen at the Stop too (bugfix Req 2.8), although
// its Match Clock still runs.
final class MatchControllerSummaryElapsedTests: XCTestCase {
    private func rig() -> ControllerRig {
        var r = ControllerRig()
        r.ctl.applyNumPeriods(2)
        r.ctl.applyHalfLength(1)
        return r
    }

    /** Advance and tick, so snapshot() is fresh. */


    /** Kickoff, Period 1, halftime, Period 2 (60 s each), ending in Halftime when [toHalftime], else Summary(FINISHED). */


        func testSummaryElapsedFrozenAfterLastEndHalf() {
        var r = rig()
        r.play(false)
        var atEnd = r.rec.elapsedMs()
        assertEquals(Id.summary, r.ctl.getState(), "state")
        assertEquals(Int64(180000), atEnd, "session elapsed at end")
        r.waitMs(5000)
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "Summary elapsed after 5 s")
        assertEquals(Int64(185000), r.ctl.snapshot().elapsedTimeMs, "snapshot keeps counting")
        r.ctl.onSummaryDone()
        r.waitMs(7000)
        assertEquals(Id.saveMenu, r.ctl.getState(), "state after done")
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "SaveMenu elapsed")
    }

        func testSummaryElapsedFrozenAfterEndMatch() {
        var r = rig()
        r.play(true)
        r.ctl.onEndMatchConfirmed()
        var atEnd = r.rec.elapsedMs()
        assertEquals(MatchState.EndReason.endedAtHalftime, r.ctl.endReason(), "end reason")
        r.waitMs(9000)
        assertEquals(atEnd, r.ctl.summaryElapsedMs(), "Summary elapsed after 9 s")
        // Resume -> Halftime: live again.
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.waitMs(1000)
        assertEquals(Id.halftime, r.ctl.getState(), "state after resume")
        assertEquals(r.rec.elapsedMs(), r.ctl.summaryElapsedMs(), "live after resume")
    }

        func testSummaryElapsedResumeThenFreezesAgain() {
        var r = rig()
        r.play(false)
        var first = r.rec.elapsedMs()!
        r.waitMs(4000)
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.waitMs(20000)
        assertEquals(Id.playing, r.ctl.getState(), "state after resume")
        assertEquals(r.rec.elapsedMs(), r.ctl.summaryElapsedMs(), "live while playing")
        r.ctl.onEndHalfConfirmed()
        var second = r.rec.elapsedMs()
        assertEquals(first + 24000, second, "second end elapsed")
        r.waitMs(6000)
        assertEquals(second, r.ctl.summaryElapsedMs(), "frozen at the second end")
    }

        func testSummaryElapsedStoppedFrozen() {
        var r = rig()
        r.ctl.onButton()
        r.waitMs(30000)
        r.ctl.onButton() // Paused
        r.ctl.onStopTapped() // Summary(STOPPED)
        r.waitMs(1000)
        assertEquals(MatchState.EndReason.stopped, r.ctl.endReason(), "end reason")
        assertEquals(Int64(30000), r.ctl.summaryElapsedMs(), "elapsed in Summary(STOPPED), frozen at the Stop")
        r.waitMs(5000)
        assertEquals(Int64(30000), r.ctl.summaryElapsedMs(), "elapsed frozen 5 s later")
    }
}

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func waitMs(_ ms: Int64) {
        time.advance(ms)
        ctl.tick()
    }
}
extension ControllerRig {
    fileprivate func play(_ toHalftime: Bool) {
        ctl.onButton()
        waitMs(60000)
        ctl.onEndHalfConfirmed()
        waitMs(60000)
        if toHalftime { return }
        ctl.onButton()
        waitMs(60000)
        ctl.onEndHalfConfirmed()
    }
}
