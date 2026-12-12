// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerFullTimeTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerFullTimeTest.mc: FULL_TIME, Extra time and the knockout
// facts (extra-time-and-penalties Req 1.1, 1.3, 1.4, 1.9-1.11, 2.3, 7.6, 7.7, 8.2-8.4, 11.8).
// Re-expressed: `rec.etLen/penHome/penAway/numPeriods` read `rec.facts`; `closedLaps` is
// `factsAtLapClose`; "setKnockoutFields count == 0" becomes "knockout facts nil"; the
// "setKnockoutFields count == 2" check is dropped (the fake keeps no per-kind count; the
// (0, 255, 255) facts at save are still checked).
final class MatchControllerFullTimeTests: XCTestCase {
    private func rig(_ knockout: Bool) -> ControllerRig {
        let r = ControllerRig()
        r.ctl.applyHalfLength(.int(6))
        r.ctl.applyEtLength(.int(5))
        r.ctl.applyKnockout(.bool(knockout))
        return r
    }

    private func playPeriod(_ r: ControllerRig, _ ms: Int64) {
        r.ctl.onButton()
        r.time.advance(ms)
        r.ctl.onEndHalfConfirmed()
        r.time.advance(30000)
    }

    private func specKo(_ r: ControllerRig) -> Bool { r.rec.createdSpec?.knockoutFields == true }

    private func ko(_ r: ControllerRig, _ et: Int?, _ ph: Int?, _ pa: Int?, file: StaticString = #filePath, line: UInt = #line) {
        let f = r.rec.facts
        XCTAssertTrue(
            f?.etLen == et && f?.penHome == ph && f?.penAway == pa,
            "knockout facts \(String(describing: f?.etLen)) \(String(describing: f?.penHome)) \(String(describing: f?.penAway))",
            file: file, line: line
        )
    }

    func testKnockoutOnFullMatchToShootout() {
        let r = rig(true)
        let c = r.ctl
        playPeriod(r, 60000)
        XCTAssertEqual(Id.halftime, c.getState())
        XCTAssertTrue(specKo(r), "spec knockout off")
        ko(r, 0, 255, 255)
        playPeriod(r, 60000)
        XCTAssertEqual(Id.fullTime, c.getState())
        XCTAssertTrue(!r.gps.enabled && r.rec.started, "GPS on or timer off in FULL_TIME")
        XCTAssertEqual(1, r.rec.count("addLap"))
        XCTAssertTrue(c.offersExtraTime())
        XCTAssertEqual(Periods.BreakKind.breakFullTime, c.breakKind())
        XCTAssertFalse(c.applyNumPeriods(.int(3)), "numPeriods change in FULL_TIME")
        c.onExtraTimeChosen()
        XCTAssertTrue(c.getState() == .halftime && c.etPlayed(), "no ET Break")
        XCTAssertEqual(Periods.BreakKind.breakEt, c.breakKind())
        ko(r, 5, 255, 255)
        XCTAssertFalse(c.applyNumPeriods(.int(3)), "numPeriods change after ET")
        c.applyEtLength(.int(6))
        ko(r, 6, 255, 255)
        playPeriod(r, 400000) // ET1, 40 s stoppage
        XCTAssertEqual(Id.halftime, c.getState())
        XCTAssertEqual(Periods.BreakKind.breakEtHalfTime, c.breakKind())
        playPeriod(r, 360000) // ET2
        XCTAssertEqual(Id.fullTime, c.getState())
        XCTAssertFalse(c.offersExtraTime())
        c.onExtraTimeChosen()
        XCTAssertEqual(Id.fullTime, c.getState(), "Extra time accepted after ET2")
        c.onPenaltiesChosen()
        XCTAssertTrue(c.getState() == .shootout && c.shootout() != nil)
        XCTAssertTrue(!r.gps.enabled && r.rec.started)
        c.onAppExit()
        let laps = r.rec.factsAtLapClose
        XCTAssertTrue(r.rec.saved && laps.count == 4, "laps \(laps)")
        if laps.count > 2 {
            XCTAssertTrue(laps[2]?.period == 3 && laps[2]?.stoppageSec == 40, "ET1 lap \(String(describing: laps[2]))")
        }
        ko(r, 6, 0, 0)
        XCTAssertEqual(2, r.rec.facts?.numPeriods)
    }

    func testKnockoutTurnedOnLaterEndMatchResume() {
        let r = rig(false)
        let c = r.ctl
        playPeriod(r, 60000)
        c.applyKnockout(.bool(true))
        playPeriod(r, 60000)
        XCTAssertEqual(Id.fullTime, c.getState())
        XCTAssertFalse(specKo(r), "spec knockout on")
        c.onEndMatchConfirmed()
        XCTAssertTrue(c.getState() == .summary && c.endReason() == .finished)
        let frozen = c.summaryElapsedMs()
        r.time.advance(60000)
        c.tick()
        XCTAssertEqual(frozen, c.summaryElapsedMs(), "Elapsed not frozen")
        c.onSummaryDone()
        let enables = r.gps.enableCalls
        let clock = c.clockMs()
        c.onResumeChosen()
        XCTAssertTrue(c.getState() == .playing && c.getPeriod() == 2)
        XCTAssertTrue(r.gps.enabled && r.gps.enableCalls == enables + 1, "GPS not on")
        XCTAssertTrue(r.rec.started && r.rec.count("addLap") == 1)
        r.time.advance(1000)
        XCTAssertEqual(clock + 1000, c.clockMs())
        c.onButton()
        c.onEndHalfConfirmed()
        c.onPenaltiesChosen()
        c.onAppExit()
        XCTAssertNil(r.rec.facts?.etLen, "knockout facts written")
        XCTAssertNil(r.rec.facts?.penHome)
    }

    func testKnockoutOffAtEndHalfFinishes() {
        let r = rig(true)
        let c = r.ctl
        playPeriod(r, 60000)
        c.applyKnockout(.bool(false))
        playPeriod(r, 60000)
        XCTAssertTrue(c.getState() == .summary && c.endReason() == .finished)
        let disables = r.gps.disableCalls
        c.onSummaryDone()
        c.onResumeChosen()
        XCTAssertTrue(r.gps.enableCalls == 2 && r.gps.disableCalls == disables, "GPS calls changed on Resume")
        c.onButton()
        c.onEndHalfConfirmed()
        c.onSummaryDone()
        XCTAssertTrue(c.onSaveChosen())
        ko(r, 0, 255, 255)
    }

    func testResumeInEtBreakKeepsNumPeriods() {
        let r = rig(true)
        let c = r.ctl
        playPeriod(r, 60000)
        playPeriod(r, 60000)
        c.onExtraTimeChosen()
        r.time.advance(20000)
        c.onEndMatchConfirmed()
        XCTAssertEqual(MatchState.EndReason.endedAtHalftime, c.endReason())
        c.onSummaryDone()
        let calls = r.rec.calls.count
        c.onResumeChosen()
        XCTAssertTrue(c.getState() == .halftime && c.breakKind() == .breakEt)
        XCTAssertEqual(2, c.numPeriods())
        XCTAssertEqual(["start"], Array(r.rec.calls[calls...]))
        XCTAssertTrue(r.rec.started && !r.gps.enabled)
        XCTAssertEqual(20000, c.halftimeMs())
    }
}
