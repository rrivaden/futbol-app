import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class MatchHostTests: XCTestCase {
    func testStartsInPreMatchWithThePreMatchModel() {
        let rig = HostRig()
        let host = rig.host()
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertNotNil(host.view.preMatch)
        XCTAssertEqual(host.view.actionBar?.labelId, "ActStart")
    }

    func testKickoffThroughTheGateShowsTheDataPage() async {
        let rig = HostRig()
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .playing)
        XCTAssertNotNil(host.view.dataPage)
        XCTAssertEqual(rig.recorder.calls.prefix(2), ["create", "start"])
    }

    func testTickAdvancesTheClockFromTheTimeSource() async {
        let rig = HostRig()
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        rig.time.advance(61_000)
        rig.ticker.fire()
        XCTAssertEqual(host.controller.clockMs(), 61_000)
        XCTAssertEqual(host.view.dataPage?.primary.clockText, Format.mmss(Format.displayClockMs(61_000, 45 * 60_000, true)))
    }

    func testScreenFollowsTheState() async {
        let rig = HostRig()
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        host.controller.onButton()
        XCTAssertEqual(host.view.state, .paused)
        XCTAssertNotNil(host.view.sideline)
        XCTAssertNil(host.view.dataPage)
        host.controller.onStopTapped()
        XCTAssertEqual(host.view.state, .summary)
        XCTAssertNotNil(host.view.summary)
        host.controller.onButton()
        XCTAssertEqual(host.view.state, .saveMenu)
        XCTAssertNotNil(host.view.saveMenu)
        XCTAssertNil(host.view.actionBar)
    }

    func testTimerRunsInTheForegroundOrDuringAMatch() async {
        let rig = HostRig()
        let host = rig.host()
        XCTAssertTrue(rig.ticker.isRunning)
        host.foreground = false
        XCTAssertFalse(rig.ticker.isRunning, "background PreMatch: no tick")
        host.foreground = true
        XCTAssertTrue(rig.ticker.isRunning)
        host.pressStart()
        await host.startTask?.value
        host.foreground = false
        XCTAssertTrue(rig.ticker.isRunning, "a Match in progress keeps the tick")
        host.controller.onButton()
        host.controller.onStopTapped()
        host.controller.onButton()
        XCTAssertTrue(host.controller.onDiscardConfirmed())
        XCTAssertFalse(rig.ticker.isRunning, "back in PreMatch in the background")
    }

    func testAGateBlockShowsItsToastAndDoesNotStart() async {
        let rig = HostRig()
        rig.gate.answer = .healthAccess
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(rig.recorder.calls, [])
        XCTAssertEqual(host.events.last?.event, .toast(textId: "HealthAccessNeeded", kind: .error))
        XCTAssertEqual(rig.lines.with("W/MatchHost").count, 1)
        XCTAssertFalse(host.starting)
    }

    func testTwoQuickPressesGiveOneKickoff() async {
        let rig = HostRig()
        rig.gate.hold = true
        let host = rig.host()
        host.pressStart()
        host.pressStart()
        await rig.settle()
        XCTAssertTrue(rig.gate.isWaiting)
        rig.gate.resume(nil)
        await host.startTask?.value
        XCTAssertEqual(rig.gate.checks, 1)
        XCTAssertEqual(rig.recorder.calls.filter { $0 == "create" }.count, 1)
        XCTAssertEqual(host.view.state, .playing)
    }

    func testCreateFailureShowsCantStart() async {
        let rig = HostRig()
        rig.recorder.createOk = false
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(host.events.last?.event, OverlayEvents.cantStart())
    }

    func testEndOfHalfBannerIsPushedOnce() async {
        let rig = HostRig()
        rig.store.values[SettingsModel.keyHalfLen] = .int(1)
        let host = rig.host()
        host.pressStart()
        await host.startTask?.value
        rig.time.advance(60_000)
        host.tick()
        host.tick()
        let banners = host.events.filter {
            if case .endOfHalfBanner = $0.event { return true }
            return false
        }
        XCTAssertEqual(banners.count, 1)
        XCTAssertEqual(rig.alerts.calls.filter { $0 == "endOfHalf" }.count, 1)
    }

    func testPreMatchShowsTheUnsyncedCountFromTheOutbox() {
        let dir = TempDir()
        defer { dir.remove() }
        let rig = HostRig()
        let outbox = Outbox(dir: dir.url, log: rig.lines.logger())
        outbox.write(MatchIds.string(MatchIds.fromKickoff(1_793_000_000_000)), Data("{}".utf8), .pending)
        outbox.write(MatchIds.string(MatchIds.fromKickoff(1_793_000_100_000)), Data("{}".utf8), .held)
        rig.outbox = outbox
        let host = rig.host()
        XCTAssertEqual(host.view.preMatch?.unsyncedCount, 1)
        XCTAssertEqual(host.view.preMatch?.unsyncedText, Strings.format("UnsyncedFormat", 1))
    }
}
