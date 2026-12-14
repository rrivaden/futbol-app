import FutbolCore
import XCTest
@testable import FutbolWatch

final class InputMapperTests: XCTestCase {
    func testTapsAreClampedIntoTheContentArea() {
        XCTAssertTrue(InputMapper.clamp(x: -5, y: 300, w: 184, h: 224) == (0, 223, 184, 224))
        XCTAssertTrue(InputMapper.clamp(x: 91.7, y: 112.2, w: 184.6, h: 224) == (91, 112, 184, 224))
        XCTAssertTrue(InputMapper.clamp(x: .nan, y: 1, w: 0, h: 0) == (0, 0, 1, 1))
    }

    func testDragsOver30PointsChangeThePage() {
        XCTAssertEqual(InputMapper.dragDirection(dx: 0, dy: -31), InputPolicy.swipeUp)
        XCTAssertEqual(InputMapper.dragDirection(dx: 5, dy: 40), InputPolicy.swipeDown)
        XCTAssertNil(InputMapper.dragDirection(dx: 0, dy: 30))
        XCTAssertNil(InputMapper.dragDirection(dx: 80, dy: 40), "mostly horizontal")
    }

    func testOneCrownDetentIsOnePage() {
        XCTAssertEqual(InputMapper.crownSteps(from: 0, to: 1), [InputPolicy.swipeUp])
        XCTAssertEqual(InputMapper.crownSteps(from: 3, to: 1), [InputPolicy.swipeDown, InputPolicy.swipeDown])
        XCTAssertEqual(InputMapper.crownSteps(from: 1.2, to: 1.4), [])
        XCTAssertEqual(InputMapper.holdSeconds, 0.8)
        XCTAssertTrue(InputMapper.tapIsHold(pressedFor: 1.2), "a 1.2 s press reported as a tap is the hold")
        XCTAssertTrue(InputMapper.tapIsHold(pressedFor: 0.8))
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: 0.3))
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: nil), "no touch-down seen")
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: .nan))
        XCTAssertTrue(InputMapper.tapIsHold(pressedFor: 1.2, movedPoints: 9.9))
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: 1.2, movedPoints: 10), "a press that moved like a drag is no hold")
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: 1.2, movedPoints: 45))
        XCTAssertFalse(InputMapper.tapIsHold(pressedFor: 1.2, movedPoints: .infinity))
        XCTAssertEqual(InputMapper.pressMovePoints, 10)
    }
}

@MainActor
final class OverlayBackTests: XCTestCase {
    private func playing() async -> (HostRig, MatchHost) {
        let rig = HostRig()
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        return (rig, host)
    }

    func testHoldAtHalftimeOpensTheMatchMenuWithEndMatch() async {
        let (_, host) = await playing()
        host.primaryAction()
        host.menuItem(MenuModel.Item(.endHalf, "End 1st half"))
        host.confirm(.endHalf)
        XCTAssertEqual(host.view.state, .halftime)
        host.hold()
        XCTAssertEqual(host.overlays, [.matchMenu])
        XCTAssertEqual(host.view.matchMenu?.items.first?.id, .endMatch)
        XCTAssertTrue(host.inputDiagnostics.hasPrefix("holds 1, last matchMenu opened"), host.inputDiagnostics)
    }
    func testBackOnAnOverlayClosesOnlyThatOverlay() async {
        let (_, host) = await playing()
        host.hold()
        XCTAssertEqual(host.overlays, [.matchMenu])
        host.menuItem(MenuModel.Item(.settings, "Settings"))
        XCTAssertEqual(host.overlays, [.settings])
        host.menuItem(MenuModel.Item(.halfLength, "Half Length"))
        XCTAssertEqual(host.overlays, [.settings, .settingsChoice(.halfLength)])
        host.back()
        XCTAssertEqual(host.overlays, [.settings])
        XCTAssertEqual(host.view.state, .playing)
        host.back()
        XCTAssertEqual(host.overlays, [])
        host.back()
        XCTAssertEqual(host.view.state, .playing, "back on a match screen does nothing")
    }

    func testTheSaveMenuIgnoresBackAndSummaryBackOpensIt() async {
        let (_, host) = await playing()
        host.controller.onButton()
        host.controller.onStopTapped()
        host.back()
        XCTAssertEqual(host.view.state, .saveMenu)
        host.back()
        XCTAssertEqual(host.view.state, .saveMenu)
        host.menuItem(MenuModel.Item(.discard, "Discard"))
        XCTAssertEqual(host.overlays, [.confirm(.discard)])
        host.back()
        XCTAssertEqual(host.overlays, [])
        XCTAssertEqual(host.view.state, .saveMenu)
    }

    func testPrimaryActionByState() async {
        let (rig, host) = await playing()
        rig.time.advance(45 * 60_000)
        host.tick()
        host.primaryAction()
        XCTAssertEqual(host.overlays, [.halfPrompt], "half due: the prompt")
        host.menuItem(MenuModel.Item(.pause, "Pause"))
        XCTAssertEqual(host.view.state, .paused)
        host.primaryAction()
        XCTAssertEqual(host.view.state, .playing)
        host.primaryAction()
        host.menuItem(MenuModel.Item(.endHalf, "End 1st half"))
        XCTAssertEqual(host.overlays, [.confirm(.endHalf)])
        host.confirm(.endHalf)
        XCTAssertEqual(host.view.state, .halftime)
        XCTAssertEqual(host.overlays, [])
    }

    func testTapsLockAndUnlock() async {
        let (rig, host) = await playing()
        host.tap(x: 10, y: 10, w: 184, h: 224)
        XCTAssertEqual(host.controller.homeScore(), 1)
        XCTAssertEqual(host.events.last.map { OverlayEvents.text($0.event) }, "GOAL!")
        host.tap(x: 150, y: 10, w: 184, h: 224)
        XCTAssertEqual(host.controller.awayScore(), 1)
        host.hold()
        host.menuItem(MenuModel.Item(.lock, "Lock"))
        XCTAssertTrue(host.view.locked)
        host.tap(x: 10, y: 10, w: 184, h: 224)
        XCTAssertEqual(host.controller.homeScore(), 1, "taps do nothing while locked")
        host.swipe(InputPolicy.swipeUp)
        XCTAssertEqual(host.page, 0, "pages do not change while locked")
        host.hold()
        XCTAssertFalse(host.view.locked)
        XCTAssertEqual(rig.unlocks, 1)
        host.swipe(InputPolicy.swipeUp)
        XCTAssertEqual(host.page, 1)
        host.tap(x: 10, y: 10, w: 184, h: 224)
        XCTAssertEqual(host.controller.homeScore(), 1, "goals only on page 0")
    }

    func testSidelineQuadrantsAndOverlayStateClose() async {
        let (_, host) = await playing()
        host.primaryAction()
        XCTAssertEqual(host.view.state, .paused)
        host.tap(x: 10, y: 200, w: 184, h: 224)
        XCTAssertEqual(host.overlays, [.confirm(.endHalf)])
        host.back()
        host.tap(x: 150, y: 10, w: 184, h: 224)
        XCTAssertEqual(host.view.state, .summary)
        host.primaryAction()
        XCTAssertEqual(host.view.state, .saveMenu)
        host.menuItem(MenuModel.Item(.resume, "Resume"))
        XCTAssertEqual(host.view.state, .playing)
        host.hold()
        XCTAssertEqual(host.overlays, [.matchMenu])
        host.controller.onButton()
        host.controller.onStopTapped()
        XCTAssertEqual(host.overlays, [], "the Match Menu closes when Summary has none")
    }

    func testUndoWithNothingToUndoToasts() async {
        let (_, host) = await playing()
        host.hold()
        host.menuItem(MenuModel.Item(.undoGoal, "Undo Goal"))
        XCTAssertEqual(host.events.last?.event, OverlayEvents.noGoals())
        XCTAssertEqual(host.overlays, [])
    }
}

@MainActor
final class AlwaysOnModelTests: XCTestCase {
    func testCountDownThenCountUpAndFixedInHalftime() async {
        let rig = HostRig()
        rig.store.values[SettingsModel.keyHalfLen] = .int(10)
        let host = rig.host()
        XCTAssertNil(host.view.alwaysOn)
        host.pressStart()
        await host.startTask?.value
        rig.time.advance(60_000)
        host.tick()
        let now = rig.time.epochMs()
        let down = try! XCTUnwrap(host.view.alwaysOn)
        XCTAssertTrue(down.running)
        XCTAssertTrue(down.countsDown)
        XCTAssertEqual(down.timerStartEpochMs, now)
        XCTAssertEqual(down.timerEndEpochMs, now + 9 * 60_000)
        XCTAssertEqual(down.scoreText, "0-0")
        XCTAssertEqual(down.periodLabel, Periods.label(1, 2))
        rig.time.advance(10 * 60_000)
        host.tick()
        let up = try! XCTUnwrap(host.view.alwaysOn)
        XCTAssertFalse(up.countsDown, "the half is due")
        XCTAssertEqual(up.timerStartEpochMs, rig.time.epochMs() - 11 * 60_000)
        host.controller.onEndHalfConfirmed()
        XCTAssertEqual(host.view.alwaysOn?.running, false)
    }

    func testCountUpWhenCountDownIsOff() async {
        let rig = HostRig()
        rig.store.values[SettingsModel.keyClockDown] = .bool(false)
        rig.store.values[SettingsModel.keyScoreOn] = .bool(false)
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        rig.time.advance(5_000)
        host.tick()
        let m = try! XCTUnwrap(host.view.alwaysOn)
        XCTAssertFalse(m.countsDown)
        XCTAssertEqual(m.timerStartEpochMs, rig.time.epochMs() - 5_000)
        XCTAssertNil(m.scoreText)
    }
}

final class LocaleUnitsTests: XCTestCase {
    func testUnitsFromTheMeasurementSystem() {
        XCTAssertEqual(LocaleUnits.units(Locale(identifier: "en_US")), .statute)
        XCTAssertEqual(LocaleUnits.units(Locale(identifier: "de_DE")), .metric)
        // Foundation gives the UK system for en_GB; it maps to metric, as on Wear.
        XCTAssertEqual(LocaleUnits.units(Locale(identifier: "en_GB")), .metric)
    }
}

@MainActor
final class SettingsItemsTests: XCTestCase {
    func testPickerRanges() {
        let s = SettingsModel(MemoryStore())
        s.load()
        let half = SettingsItems.choices(.halfLength, s)
        XCTAssertEqual(half.items.compactMap(\.value), Array(1...60))
        XCTAssertEqual(half.focus, 44)
        XCTAssertEqual(SettingsItems.choices(.etLength, s).items.count, 45)
        XCTAssertEqual(SettingsItems.choices(.position, s).items.compactMap(\.value), [0, 1, 2, 3, 4])
        let hr = SettingsItems.choices(.maxHr, s)
        XCTAssertEqual(hr.items.first?.label, "Off")
        XCTAssertEqual(hr.items.compactMap(\.value), [0] + Array(100...230))
        XCTAssertEqual(hr.focus, 0)
    }

    func testChoicesAndTogglesThroughTheHost() {
        let rig = HostRig()
        let host = rig.host()
        host.hold()
        XCTAssertEqual(host.overlays, [.settings])
        host.menuItem(MenuModel.Item(.maxHr, "Max HR"))
        host.settingChosen(.maxHr, 185)
        XCTAssertEqual(host.settings.maxHr(), 185)
        XCTAssertEqual(host.overlays, [.settings], "the list closes, Settings stays")
        XCTAssertEqual(SettingsItems.choices(.maxHr, host.settings).focus, 86)
        host.settingChosen(.maxHr, 0)
        XCTAssertNil(host.settings.maxHr(), "Off")
        host.settingChosen(.halfLength, 20)
        XCTAssertEqual(host.settings.halfLength(), 20)
        XCTAssertEqual(host.view.preMatch?.halfText, Strings.format("HalfFormat", 20, 2))
        host.menuItem(MenuModel.Item(.countDown, "Count down"))
        XCTAssertFalse(host.settings.clockDown())
        XCTAssertEqual(host.settingsMenu.items.first { $0.id == .countDown }?.toggle, false)
        XCTAssertEqual(rig.store.values[SettingsModel.keyHalfLen], .int(20))
    }
}
