// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerFlowTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerFlowTest.mc: End Half (non-last and last), Halftime ->
// next Period, Resume from STOPPED and FINISHED, Save/Discard, tick (alert, sampling), lock,
// minNumPeriods, settings wrappers and onAppExit.
// Re-expressed: call logs drop the field calls; `lapPeriod`/`lapStoppageSec`/`halfLen`/
// `numPeriods` read `rec.facts`; `closedLaps` is `factsAtLapClose`. The Garmin FlowGps records
// the recorder call count at disable() to check "GPS off after the lap fields"; here $0 records
// the lifecycle call count and the facts at that moment.
final class MatchControllerFlowTests: XCTestCase {
    /** GPS port that records the recorder state when disabled, around a FakeGps. */
    private final class FlowGps: GpsPort {
        let rec: FakeRecorder
        let inner = FakeGps()
        init(_ rec: FakeRecorder) { self.rec = rec }
        var recCallsAtDisable: Int? = nil
        var factsAtDisable: MatchFacts? = nil
        func enable() { inner.enable() }
        func disable() {
            recCallsAtDisable = rec.calls.count
            factsAtDisable = rec.facts
            inner.disable()
        }
    }

    private final class FlowRig {
        init() { kotlinInit() }
        lazy var time = FakeTime(1000)
        lazy var rec = FakeRecorder(time)
        lazy var met = FakeMetrics(rec)
        lazy var gps = FlowGps(rec)
        lazy var alr = FakeAlerts()
        lazy var settings = SettingsModel(FakeStore()).also { $0.load() }
        lazy var ctl = MatchController(rec, met, gps, alr, time, settings, FakeJournal(), FakeLogger())
        lazy var updates = 0
        lazy var stateChanges = 0

        func kotlinInit() {
            ctl.setOnUpdate { [self] in updates += 1 }
            ctl.setOnStateChange { [self] in stateChanges += 1 }
        }

        func toHalftime(_ ms: Int64) -> Bool {
            ctl.onButton()
            time.advance(ms)
            ctl.onEndHalfConfirmed()
            return ctl.getState() == Id.halftime
        }

        func finishToSaveMenu() -> Bool {
            ctl.onEndHalfConfirmed()
            ctl.onSummaryDone()
            return ctl.getState() == Id.saveMenu && ctl.endReason() == MatchState.EndReason.finished
        }

        func stopToSaveMenu() -> Bool {
            ctl.onButton()
            ctl.onStopTapped()
            ctl.onSummaryDone()
            return ctl.getState() == Id.saveMenu && ctl.endReason() == MatchState.EndReason.stopped
        }

        func callsFrom(_ from: Int) -> [String] { return rec.calls.subList(from, rec.calls.count).toList() }

        func laps() -> [(Int, Int)] { return rec.factsAtLapClose.map { (($0?.period ?? -1), ($0?.stoppageSec ?? -1)) } }
    }

        func testEndHalfToHalftimeThenNextPeriod() {
        var r = FlowRig()
        assertTrue(r.toHalftime(46 * Int64(60000)), "not Halftime")
        assertEquals(["create", "start"], r.rec.calls) // Garmin callsFrom(3) == ["setLapFields"]
        assertTrue(r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 60, "lap facts not 1/60")
        assertTrue(r.rec.factsAtLapClose.isEmpty, "lap closed at End Half")
        assertTrue(r.rec.started && !r.gps.inner.enabled, "recorder stopped or GPS on")
        // GPS off after the lap facts: the facts at disable() already carry Period 1 / 60 s.
        assertTrue(r.gps.factsAtDisable?.stoppageSec == 60 && r.gps.recCallsAtDisable == 2, "GPS off not after lap facts")
        r.time.advance(300000)
        assertEquals(46 * Int64(60000), r.ctl.clockMs(), "clock Halftime.contains(moved)")
        assertEquals(Int64(300000), r.ctl.halftimeMs())
        assertEquals(46 * Int64(60000), r.ctl.periodPlayingMs())
        var ps = r.ctl.periodStats()
        assertTrue(ps.count == 1 && ps[0].period == 1 && ps[0].stoppageMs == Int64(60000), "period 1 record wrong")
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.rec.calls.count == 2 && r.ctl.getState() == Id.halftime, "End Half Halftime.contains(acted)")
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.getPeriod() == 2, "not Playing Period 2")
        assertEquals(["addLap"], r.callsFrom(2))
        assertEquals([(1, 60)], r.laps())
        assertTrue(r.gps.inner.enabled && r.rec.started && r.ctl.clockMs() == Int64(0), "kickoff resets wrong")
        assertEquals(Int64(0), r.ctl.halftimeMs())
        r.time.advance(10000)
        assertTrue(r.ctl.clockMs() == Int64(10000) && r.ctl.periodPlayingMs() == Int64(10000))
        assertEquals(2, r.ctl.periodStats().count)
        assertEquals(46 * Int64(60000) + 10000, r.ctl.totalPlayingMs())
    }

        func testEndHalfFromPaused() {
        var r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        r.ctl.onButton()
        r.time.advance(30000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(Id.halftime, r.ctl.getState())
        assertEquals(["create", "start"], r.rec.calls)
        assertTrue(r.ctl.clockMs() == Int64(90000) && r.ctl.periodPlayingMs() == Int64(60000), "clock/playing time wrong")
        assertFalse(r.gps.inner.enabled)
    }

        func testEndHalfLastToSummary() {
        var r = FlowRig()
        assertTrue(r.ctl.applyNumPeriods(1))
        r.ctl.onButton()
        r.time.advance(47 * Int64(60000))
        r.ctl.setLocked(true)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.summary && r.ctl.endReason() == MatchState.EndReason.finished)
        assertEquals(["stop"], r.callsFrom(2))
        assertTrue(r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 120, "lap facts")
        assertFalse(r.ctl.isLocked(), "lock not cleared on Summary")
        assertTrue(r.gps.inner.enabled, "GPS Summary.contains(off)")
        r.time.advance(60000)
        assertEquals(47 * Int64(60000), r.ctl.clockMs())
        r.ctl.setLocked(true)
        assertFalse(r.ctl.isLocked(), "lock Summary.contains(accepted)")
    }

        func testResumeFromFinished() {
        var r = FlowRig()
        r.ctl.applyNumPeriods(1)
        r.ctl.onButton()
        r.time.advance(45 * Int64(60000))
        assertTrue(r.finishToSaveMenu())
        r.time.advance(120000)
        var n = r.rec.calls.count
        r.ctl.onResumeChosen()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.endReason() == nil && r.ctl.getPeriod() == 1)
        assertEquals(["start"], r.callsFrom(n))
        assertEquals(45 * Int64(60000), r.ctl.clockMs())
        r.time.advance(30000)
        assertEquals(45 * Int64(60000) + 30000, r.ctl.clockMs())
        var ps = r.ctl.periodStats()
        assertTrue(ps.count == 1 && ps[0].playingMs == 45 * Int64(60000) + 30000, "reopened record wrong")
        assertEquals(45 * Int64(60000) + 30000, r.ctl.totalPlayingMs(), "total counts record twice")
        assertTrue(r.finishToSaveMenu())
        assertTrue(r.ctl.onSaveChosen())
        assertTrue(r.rec.count("addLap") == 0 && r.rec.factsAtLapClose.count == 1, "laps \(ks(r.rec.factsAtLapClose))")
    }

        func testResumeFromStopped() {
        var r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.time.advance(40000)
        var n = r.rec.calls.count
        r.ctl.onResumeChosen()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.endReason() == nil)
        assertEquals(["start"], r.callsFrom(n))
        assertTrue(r.ctl.clockMs() == Int64(100000) && r.ctl.periodPlayingMs() == Int64(60000), "clock or playing time wrong")
        assertTrue(r.rec.started && r.gps.inner.enabled)
    }

        func testSaveSuccess() {
        var r = FlowRig()
        assertTrue(r.toHalftime(46 * Int64(60000)))
        r.ctl.onButton()
        r.time.advance(48 * Int64(60000))
        assertTrue(r.finishToSaveMenu())
        assertEquals(94 * Int64(60000), r.ctl.totalPlayingMs())
        var n = r.rec.calls.count
        var changes = r.stateChanges
        assertTrue(r.ctl.onSaveChosen())
        assertEquals(["save"], r.callsFrom(n))
        assertEquals([(1, 60), (2, 180)], r.laps())
        assertTrue(!r.gps.inner.enabled && r.gps.recCallsAtDisable == r.rec.calls.count, "GPS not off after save")
        assertTrue(r.ctl.getState() == Id.preMatch && r.stateChanges == changes + 1)
        assertTrue(
            r.ctl.getPeriod() == 0 && r.ctl.clockMs() == Int64(0) && r.ctl.endReason() == nil &&
                r.ctl.totalPlayingMs() == nil && r.ctl.periodStats().isEmpty,
            "match not reset",
        )
        r.ctl.onButton()
        assertTrue(r.ctl.getPeriod() == 1 && r.ctl.periodStats().count == 1, "second match not clean")
    }

        func testSaveFailure() {
        var r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.rec.failSave = true
        assertFalse(r.ctl.onSaveChosen())
        assertTrue(r.ctl.getState() == Id.saveMenu && r.ctl.endReason() == MatchState.EndReason.stopped)
        assertTrue(r.gps.inner.enabled && r.gps.inner.disableCalls == 0)
        r.rec.failSave = false
        assertTrue(r.ctl.onSaveChosen() && r.ctl.getState() == Id.preMatch, "retry failed")
        assertTrue(r.rec.saved && r.rec.factsAtLapClose.count == 1)
    }

        func testDiscard() {
        var r = FlowRig()
        r.ctl.onButton()
        r.time.advance(60000)
        assertTrue(r.stopToSaveMenu())
        r.rec.failDiscard = true
        assertFalse(r.ctl.onDiscardConfirmed())
        assertTrue(r.ctl.getState() == Id.saveMenu && r.gps.inner.enabled)
        r.rec.failDiscard = false
        assertTrue(r.ctl.onDiscardConfirmed())
        assertTrue(r.ctl.getState() == Id.preMatch && !r.gps.inner.enabled && r.rec.discarded && r.rec.count("save") == 0)
        assertTrue(!r.ctl.onDiscardConfirmed() && !r.ctl.onSaveChosen(), "save/discard PreMatch.contains(allowed)")
    }

        func testTickAlert() {
        var r = FlowRig()
        r.ctl.applyHalfLength(1)
        r.ctl.onButton()
        r.time.advance(59000)
        r.ctl.tick()
        assertEquals(0, r.alr.endOfHalfCount, "alert before Half Length")
        r.ctl.onButton()
        r.time.advance(1000)
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "alert not fired at 60 s while paused")
        r.time.advance(10000)
        r.ctl.tick()
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "alert fired twice")
        var n = r.rec.calls.count
        var f = r.rec.updateFactsCount
        assertTrue(r.ctl.applyHalfLength(2))
        assertEquals([], r.callsFrom(n))
        assertEquals(f + 1, r.rec.updateFactsCount, "session facts not pushed once")
        assertEquals(2, r.rec.facts?.halfLen, "half length fact not pushed")
        r.time.advance(49000)
        r.ctl.tick()
        assertEquals(1, r.alr.endOfHalfCount, "re-armed alert fired early")
        r.time.advance(1000)
        r.ctl.tick()
        assertEquals(2, r.alr.endOfHalfCount, "re-armed alert did not fire")
        r.ctl.applyHalfLength(1)
        r.ctl.tick()
        assertEquals(2, r.alr.endOfHalfCount, "alert re-armed below the clock")
        assertTrue(!r.ctl.applyHalfLength(61) && r.settings.halfLength() == 1, "invalid half length accepted")
    }

        func testTickSamplesOnlyWhilePlaying() {
        var r = FlowRig()
        r.ctl.onButton()
        r.time.advance(10000)
        r.met.hr = 150
        r.ctl.tick()
        r.ctl.onButton()
        r.met.hr = 200
        r.time.advance(10000)
        r.ctl.tick()
        assertEquals(200, r.ctl.snapshot().hr, "snapshot not from last tick")
        r.ctl.onButton()
        r.met.hr = 100
        r.time.advance(10000)
        var updates = r.updates
        r.ctl.tick()
        assertEquals(updates + 1, r.updates, "tick did not call update")
        var ps = r.ctl.periodStats()
        assertTrue(ps.count == 1 && ps[0].avgHr == 125 && ps[0].maxHr == 150, "paused sample counted: avg \(ks(ps[0].avgHr)) max \(ks(ps[0].maxHr))")
        assertTrue(ps[0].playingMs == Int64(20000) && ps[0].durationMs == Int64(30000), "times wrong")
    }

        func testMinNumPeriods() {
        var r = FlowRig()
        assertEquals(1, r.ctl.minNumPeriods())
        r.ctl.onButton()
        assertEquals(1, r.ctl.minNumPeriods())
        r.ctl.onButton()
        assertEquals(1, r.ctl.minNumPeriods())
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(2, r.ctl.minNumPeriods())
        assertTrue(!r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2)
        r.ctl.onButton()
        assertEquals(2, r.ctl.minNumPeriods())
        assertTrue(!r.ctl.applyNumPeriods(1) && r.settings.numPeriods() == 2)
        assertTrue(r.ctl.applyNumPeriods(3) && r.rec.facts?.numPeriods == 3, "numPeriods 3 not applied/pushed")
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.halftime && r.ctl.minNumPeriods() == 3)
        r.ctl.onButton()
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.summary && r.ctl.minNumPeriods() == 3)
    }

        func testAppExitSaves() {
        var r = FlowRig()
        r.ctl.onAppExit()
        assertTrue(r.rec.calls.isEmpty && r.gps.inner.disableCalls == 1, "PreMatch exit touched recorder")
        assertEquals(0, r.rec.updateFactsCount)
        r.ctl.onButton()
        r.time.advance(50 * Int64(60000))
        var n = r.rec.calls.count
        r.ctl.onAppExit()
        assertEquals(["stop", "save"], r.callsFrom(n))
        assertTrue(r.rec.saved && r.rec.facts?.period == 1 && r.rec.facts?.stoppageSec == 300, "not saved with final lap facts")
        assertTrue(!r.gps.inner.enabled && r.gps.recCallsAtDisable == r.rec.calls.count, "GPS not off after save")
    }

        func testLockStates() {
        var r = FlowRig()
        r.ctl.setLocked(true)
        assertFalse(r.ctl.isLocked(), "PreMatch.contains(locked)")
        r.ctl.onButton()
        r.ctl.setLocked(true)
        assertTrue(r.ctl.isLocked())
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.halftime && r.ctl.isLocked())
        r.ctl.onButton()
        assertTrue(r.ctl.getState() == Id.playing && r.ctl.isLocked())
        r.ctl.onButton()
        r.ctl.onStopTapped()
        assertEquals(Id.paused, r.ctl.getState(), "Stop tap acted while locked")
        r.ctl.setLocked(false)
        assertFalse(r.ctl.isLocked())
        r.ctl.setLocked(true)
        r.ctl.onEndHalfConfirmed()
        assertTrue(r.ctl.getState() == Id.summary && !r.ctl.isLocked(), "lock not cleared on Summary")
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.ctl.setLocked(true)
        r.ctl.onAppExit()
        assertTrue(r.ctl.getState() == Id.preMatch && !r.ctl.isLocked(), "lock not cleared on PreMatch")
    }
}
