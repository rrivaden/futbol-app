// Task 7.5 (presenters): texts pinned from the Garmin UI (function named in each test).
import XCTest
@testable import FutbolCore

final class MenuModelTests: XCTestCase {
    private func toSaveMenu(_ r: ControllerRig) {
        r.ctl.onButton()
        r.run(5000)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
    }

    // SaveMenu.mc open 69-75; present-menus-01 "end reason LOST: Resume disabled".
    func testSaveMenuResumeDisabledWhenLost() {
        let r = ControllerRig()
        toSaveMenu(r)
        var m = MenuModel.saveMenu(r.ctl)
        XCTAssertEqual(m.items.map(\.id), [.save, .discard, .resume])
        XCTAssertTrue(m.items[2].enabled, "Resume enabled with STOPPED")
        r.ctl.onRecorderLost()
        m = MenuModel.saveMenu(r.ctl)
        XCTAssertEqual(m.items.count, 3)
        XCTAssertEqual(m.items[2].id, .resume)
        XCTAssertFalse(m.items[2].enabled)
        XCTAssertNil(m.title)
    }

    // MatchMenu.mc MatchMenuDelegate.open 99-127.
    func testMatchMenuItems() throws {
        let r = ControllerRig()
        XCTAssertNil(MenuModel.matchMenu(r.ctl, r.settings))
        r.ctl.onButton()
        r.ctl.onGoal(true)
        let m = try XCTUnwrap(MenuModel.matchMenu(r.ctl, r.settings))
        XCTAssertEqual(m.items.map(\.label), ["End 2nd half".replacingOccurrences(of: "2nd", with: "1st"), "Settings", "Lock", "Undo Goal"])
        XCTAssertEqual(m.items[3].sublabel, "1-0")
    }

    // SettingsMenu.mc create 65-82 with Max HR (Requirement 6.3).
    func testSettingsMenu() {
        let r = ControllerRig()
        var m = MenuModel.settings(r.ctl, r.settings)
        XCTAssertEqual(m.items.map(\.label), ["Half Length", "ET length", "Position", "Score tracking", "Count down", "Knockout match", "Max HR"])
        XCTAssertEqual(m.items[0].sublabel, "45 min")
        XCTAssertEqual(m.items[6].sublabel, "Off")
        r.ctl.applyMaxHr(.int(190))
        r.ctl.onButton()
        m = MenuModel.settings(r.ctl, r.settings)
        XCTAssertEqual(m.items[6].sublabel, "190")
        XCTAssertEqual(m.items[3].sublabel, "Next match")
        XCTAssertEqual(MenuModel.halfLengthChoices(r.settings).focus, 44)
        XCTAssertEqual(MenuModel.positionChoices(r.settings).items.map(\.label), ["None", "GK", "DEF", "MID", "FWD"])
    }
}

final class InMatchModelTests: XCTestCase {
    // PreMatchView.mc onUpdate 120-147 (replaces PreMatchViewTest).
    func testPreMatchModel() {
        let r = ControllerRig()
        r.met.gps = .weak
        r.met.hrSensorOk = true
        r.ctl.tick()
        let m = PreMatchModel.build(r.ctl, r.settings, unsyncedCount: 2)
        XCTAssertEqual(m.gpsText, "GPS weak")
        XCTAssertEqual(m.gpsIcon, .stoppage)
        XCTAssertEqual(m.hrText, "HR OK")
        XCTAssertEqual(m.halfText, "45 min × 2")
        XCTAssertEqual(m.unsyncedText, "2 not synced")
        XCTAssertNil(PreMatchModel.build(r.ctl, r.settings).unsyncedText)
    }

    // DataPageView.mc _drawPrimary 205-244 and _drawSecondary 330-353.
    func testDataPageModel() {
        let r = ControllerRig()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.applyClockDown(.bool(false))
        r.ctl.onButton()
        r.met.hr = 150
        r.met.distanceM = 1234
        r.run(90_000)
        let m = DataPageModel.build(r.ctl, r.settings, zones: [100, 120, 140, 160, 180, 200])
        XCTAssertEqual(m.primary.clockText, "01:30")
        XCTAssertEqual(m.primary.stoppageText, "+00:30")
        XCTAssertTrue(m.primary.inStoppage)
        XCTAssertEqual(m.primary.distanceText, "1.23 km")
        XCTAssertEqual(m.primary.hrZone, 3)
        XCTAssertEqual(m.primary.hrZoneColor, .zone3)
        XCTAssertEqual(m.primary.periodLabel, "1H")
        XCTAssertEqual(m.secondary.maxSpeedUnit, "Max km/h")
        XCTAssertEqual(m.primary.presentFields()["hrZoneColor"], .name("ZONE_3"))
    }

    // Renderer.endHalfLabel 266-269, Renderer.periodName 194-213, breakTitle 238-254.
    func testLabels() {
        XCTAssertEqual(Labels.periodName(3, 4), "Period 3")
        XCTAssertEqual(Labels.periodName(3, 2), "1st ET half")
        XCTAssertEqual(Labels.endHalfLabel(2, 2, confirm: true), "End 2nd half?")
        XCTAssertEqual(Labels.breakTitleId(.breakEt), "ExtraTimeTitle")
        XCTAssertEqual(Labels.distanceText(nil, .metric), "--")
        XCTAssertEqual(Labels.speedText(10, .statute), "22.4 mph")
    }

    // ShootoutView.mc _drawMarks 266-305: last 5 kicks, "+k" for older ones.
    func testShootoutMarks() {
        let r = ControllerRig()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.applyKnockout(.bool(true))
        r.ctl.onButton()
        r.run(60_000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onButton()
        r.run(60_000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onPenaltiesChosen()
        for i in 0..<7 { r.ctl.onKick(true, i % 2 == 0); r.ctl.onKick(false, i % 2 == 0) }
        let m = ShootoutModel.build(r.ctl)
        XCTAssertEqual(m.home.kicks.count, 5)
        XCTAssertEqual(m.home.hidden, 2)
        XCTAssertEqual(m.home.hiddenText, "+2")
        XCTAssertEqual(m.homeScoreText, "4")
        XCTAssertFalse(m.decided)
    }

    // SummaryView.mc _drawTotals 146-167, _drawHeader 172-197.
    func testSummaryPages() {
        let r = ControllerRig()
        r.ctl.applyScoreEnabled(.bool(false))
        r.ctl.onButton()
        r.run(10_000)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        let m = SummaryModel.build(r.ctl, r.settings)
        XCTAssertEqual(m.pages.count, 2)
        guard case .totals(let header, let rows) = m.pages[0] else { return XCTFail("page 0") }
        XCTAssertEqual(header, .fullTime(text: "Full time"))
        XCTAssertEqual(rows.map(\.id), [.play, .sideline, .elapsed, .distance, .hr, .maxSpeed, .calories])
        XCTAssertEqual(rows[0].value, "00:10")
        XCTAssertEqual(m.pages[1].variantName, "PeriodPage")
    }

    // Action_Bar labels (design "Strings"; present-action-bar-01).
    func testActionBar() {
        let r = ControllerRig()
        XCTAssertEqual(ActionBarModel.build(r.ctl)?.labelId, "ActStart")
        r.ctl.onButton()
        XCTAssertEqual(ActionBarModel.build(r.ctl)?.label, "Sideline")
        r.ctl.onButton()
        XCTAssertEqual(ActionBarModel.build(r.ctl)?.label, "On pitch")
        r.ctl.onStopTapped()
        XCTAssertEqual(ActionBarModel.build(r.ctl)?.label, "Options")
        r.ctl.onSummaryDone()
        XCTAssertNil(ActionBarModel.build(r.ctl))
    }
}
