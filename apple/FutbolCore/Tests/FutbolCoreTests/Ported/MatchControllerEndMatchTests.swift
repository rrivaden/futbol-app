// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerEndMatchTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerEndMatchTest.mc: endHalfDue() (Req 7.7) and End Match
// from Halftime (Req 1.6, 6.10, 7.8). Re-expressed: `closedLaps` [period, stoppageSec] is
// `factsAtLapClose`; `rec.numPeriods` is `rec.facts.numPeriods`.
final class MatchControllerEndMatchTests: XCTestCase {
    private lazy var rig = { [self] (numPeriods: Int, halfLen: Int) in ControllerRig().also {
        $0.ctl.applyNumPeriods(numPeriods)
        $0.ctl.applyHalfLength(halfLen)
    } }





        func testEndHalfDueAroundBoundary() {
        var r = rig(2, 1)
        var c = r.ctl
        assertFalse(c.endHalfDue(), "PreMatch.contains(due)")
        c.onButton()
        r.time.advance(59999)
        assertFalse(c.endHalfDue(), "due at 59999 ms")
        r.time.advance(1)
        assertTrue(c.endHalfDue(), "not due at 60000 ms")
        c.setLocked(true)
        assertTrue(c.endHalfDue(), "lock changes endHalfDue")
        c.setLocked(false)
        c.onButton()
        assertTrue(c.getState() == Id.paused && !c.endHalfDue(), "Paused.contains(due)")
        c.onButton()
        assertTrue(c.endHalfDue(), "not due after resume")
        c.applyHalfLength(2)
        assertFalse(c.endHalfDue(), "due after Half Length raised")
        r.time.advance(60000)
        assertTrue(c.endHalfDue(), "not due at new Half Length")
        c.onEndHalfConfirmed()
        assertTrue(c.getState() == Id.halftime && !c.endHalfDue(), "Halftime.contains(due)")
    }

        func testEndMatchAfterOnePeriodSavesOneLap() {
        var r = rig(2, 1)
        var c = r.ctl
        r.playToHalftime(1, 90000)
        r.time.advance(120000)
        c.setLocked(true)
        var calls = r.rec.calls.count
        var gpsCalls = r.gps.enableCalls + r.gps.disableCalls
        c.onEndMatchConfirmed()
        assertEquals(Id.summary, c.getState())
        assertEquals(MatchState.EndReason.endedAtHalftime, c.endReason())
        assertTrue(c.getPeriod() == 1 && c.clockMs() == Int64(90000), "period/clock")
        assertFalse(c.isLocked(), "lock not cleared")
        assertEquals(["stop"], r.rec.calls.subList(calls, r.rec.calls.count))
        assertFalse(r.rec.started)
        assertTrue(!r.gps.enabled && r.gps.enableCalls + r.gps.disableCalls == gpsCalls, "GPS touched on End Match")
        assertEquals(Int64(0), c.halftimeMs())
        var ps = c.periodStats()
        assertTrue(ps.count == 1 && ps[0].period == 1, "periodStats \(ks(ps.count))")
        assertEquals(1, c.minNumPeriods())
        r.time.advance(30000)
        assertEquals(Int64(90000), c.clockMs(), "clock Summary.contains(moved)")
        c.onSummaryDone()
        assertTrue(c.getState() == Id.saveMenu && c.minNumPeriods() == 1)
        assertTrue(c.onSaveChosen(), "save failed")
        assertEquals([(1, 30)], r.laps())
        assertEquals(0, r.rec.count("addLap"))
        assertTrue(c.getState() == Id.preMatch && !r.gps.enabled, "not clean PreMatch")
    }

        func testEndMatchAfterTwoPeriodsSavesTwoLaps() {
        var r = rig(3, 1)
        var c = r.ctl
        r.playToHalftime(2, 75000)
        c.onEndMatchConfirmed()
        assertTrue(c.getState() == Id.summary && c.getPeriod() == 2)
        assertEquals(2, c.periodStats().count)
        c.onButton()
        assertTrue(c.onSaveChosen(), "save failed")
        assertEquals([(1, 15), (2, 15)], r.laps())
        assertEquals(1, r.rec.count("addLap"))
    }

        func testResumeAfterEndMatchReturnsToHalftime() {
        var r = rig(2, 1)
        var c = r.ctl
        r.playToHalftime(1, 70000)
        r.time.advance(120000)
        c.onEndMatchConfirmed()
        r.time.advance(300000)
        c.onSummaryDone()
        r.time.advance(5000)
        var calls = r.rec.calls.count
        c.onResumeChosen()
        assertEquals(Id.halftime, c.getState())
        assertTrue(c.getPeriod() == 1 && c.clockMs() == Int64(70000) && c.endReason() == nil)
        assertEquals(Int64(120000), c.halftimeMs())
        assertEquals(["start"], r.rec.calls.subList(calls, r.rec.calls.count))
        assertTrue(r.rec.started)
        assertFalse(r.gps.enabled, "GPS on after Resume")
        assertEquals(2, c.minNumPeriods())
        r.time.advance(10000)
        assertTrue(c.halftimeMs() == Int64(130000) && c.clockMs() == Int64(70000))
        c.onButton()
        assertTrue(c.getState() == Id.playing && c.getPeriod() == 2 && c.clockMs() == Int64(0), "kickoff after Resume")
        assertTrue(r.gps.enabled && r.rec.started)
        assertEquals([(1, 10)], r.laps())
    }

        func testResumeAfterEndMatchRaisesNumPeriods() {
        var r = rig(2, 1)
        var c = r.ctl
        r.playToHalftime(1, 30000)
        c.onEndMatchConfirmed()
        c.onSummaryDone()
        assertTrue(c.applyNumPeriods(1), "numPeriods 1 SaveMenu.contains(rejected) (min k)")
        c.onResumeChosen()
        assertEquals(Id.halftime, c.getState())
        assertEquals(2, r.settings.numPeriods())
        assertEquals(2, r.rec.facts?.numPeriods, "numPeriods fact")
    }

        func testEndMatchIgnoredOutsideHalftime() {
        var r = rig(1, 1)
        var c = r.ctl
        for k in 0..<5 {
            switch k {
                case 1, 2:
                    c.onButton()
                case 3:
                    c.onEndHalfConfirmed()
                case 4:
                    c.onSummaryDone()
                default:
                    break
            }
            var st = c.getState()
            var calls = r.rec.calls.count
            var facts = r.rec.updateFactsCount
            var reason = c.endReason()
            c.onEndMatchConfirmed()
            assertTrue(
                c.getState() == st && c.endReason() == reason && r.rec.calls.count == calls && r.rec.updateFactsCount == facts,
                "End Match state.contains(acted) \(ks(st))",
            )
        }
    }

        func testAppExitAfterEndMatchSavesKLaps() {
        var r = rig(3, 1)
        var c = r.ctl
        r.playToHalftime(2, 60000)
        c.onEndMatchConfirmed()
        c.onAppExit()
        assertTrue(c.getState() == Id.preMatch && !r.gps.enabled)
        assertEquals(1, r.rec.count("save"))
        assertEquals([(1, 0), (2, 0)], r.laps())
    }
}

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func playToHalftime(_ n: Int, _ ms: Int64) {
        for p in 1...n {
            ctl.onButton()
            time.advance(ms)
            ctl.onEndHalfConfirmed()
            if p < n { time.advance(60000) }
        }
    }
}
extension ControllerRig {
    fileprivate func laps() -> [(Int, Int)] { return rec.factsAtLapClose.map { (($0?.period ?? -1), ($0?.stoppageSec ?? -1)) } }
}
