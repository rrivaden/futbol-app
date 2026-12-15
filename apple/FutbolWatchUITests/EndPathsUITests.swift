import XCTest

/// Every end path of `shared/vectors/end-paths.json` in demo mode (`-FutbolDemoManual`: each
/// Primary_Action in Playing first jumps to the end of the Period), with a screenshot of every
/// screen (task 8.10). The Primary_Action is the visible Action_Bar (Double Tap cannot be
/// driven on the simulator, S6).
final class EndPathsUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// Set around the first `app.launch()` of `launch(_:)`; `record(_:)` then keeps the issue
    /// back instead of failing the test.
    private var firstLaunch = false
    private var droppedLaunchIssue: String?

    override func record(_ issue: XCTIssue) {
        if firstLaunch && droppedLaunchIssue == nil {
            droppedLaunchIssue = issue.compactDescription
            return
        }
        super.record(issue)
    }

    /// `app.launch()`, once more when the first launch fails: the first test of
    /// 20261215-034758-416c56ac waited 72 s for "system app quiescence", then failed with
    /// "Application ... does not have a process ID". A second failure fails the test.
    @MainActor
    private func launch(_ app: XCUIApplication) {
        continueAfterFailure = true
        droppedLaunchIssue = nil
        firstLaunch = true
        app.launch()
        firstLaunch = false
        continueAfterFailure = false
        guard droppedLaunchIssue != nil || app.state != .runningForeground else { return }
        let a = XCTAttachment(string: "relaunch after: \(droppedLaunchIssue ?? "state \(app.state.rawValue)")")
        a.name = "launch-retry"
        a.lifetime = .keepAlways
        add(a)
        app.terminate()
        app.launch()
    }

    /// A hold during Playing opens the Match Menu (cycle 7: tells a Halftime-only hold failure
    /// from a hold that never works).
    @MainActor
    func testHoldInPlayingOpensTheMatchMenu() {
        let app = WatchUI.demo()
        launch(app)
        let ui = WatchUI(app: app, test: self)
        ui.wait("futbol.prematch")
        ui.action()
        ui.hold("futbol.datapage.0")
        ui.shot("playing-match-menu")
        ui.wait("futbol.menu.settings", "Match Menu not shown after a hold in Playing")
    }
    /// Kickoff, then the half is due: the half prompt is open.
    @MainActor
    private func kickoffToHalfPrompt(_ ui: WatchUI, _ name: String) {
        ui.wait("futbol.prematch")
        ui.shot("\(name)-prematch")
        ui.action()
        ui.wait("futbol.datapage.0")
        ui.shot("\(name)-playing")
        ui.action()
        ui.wait("futbol.menu.end_half", "half prompt not shown")
        ui.shot("\(name)-half-prompt")
    }

    @MainActor
    private func endHalf(_ ui: WatchUI, _ name: String) {
        ui.menu("end_half")
        ui.confirm()
    }

    @MainActor
    func testStoppedResumeDiscard() {
        let app = WatchUI.demo()
        launch(app)
        let ui = WatchUI(app: app, test: self)
        kickoffToHalfPrompt(ui, "stopped")
        ui.menu("pause")
        ui.wait("futbol.sideline")
        ui.shot("stopped-sideline")
        ui.tap("futbol.sideline", x: 0.75, y: 0.25)
        ui.wait("futbol.summary")
        ui.shot("stopped-summary")
        ui.action()
        ui.wait("futbol.savemenu")
        ui.shot("stopped-save-menu")
        ui.menu("resume")
        ui.wait("futbol.datapage.0")
        ui.shot("stopped-resumed")
        ui.action()
        ui.menu("pause")
        ui.tap("futbol.sideline", x: 0.75, y: 0.25)
        ui.action()
        ui.menu("discard")
        ui.shot("stopped-discard-confirm")
        ui.confirm()
        ui.wait("futbol.prematch")
        ui.shot("stopped-prematch")
    }

    @MainActor
    func testFinishedSave() {
        let app = WatchUI.demo()
        launch(app)
        let ui = WatchUI(app: app, test: self)
        kickoffToHalfPrompt(ui, "finished")
        endHalf(ui, "finished")
        ui.wait("futbol.break")
        ui.shot("finished-halftime")
        ui.action()
        ui.wait("futbol.datapage.0")
        ui.action()
        ui.wait("futbol.menu.end_half")
        ui.shot("finished-full-prompt")
        endHalf(ui, "finished")
        ui.wait("futbol.summary")
        ui.shot("finished-summary")
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
        ui.wait("futbol.prematch")
        ui.shot("finished-saved")
    }

    @MainActor
    func testEndedAtHalftimeResumeSave() {
        let app = WatchUI.demo()
        launch(app)
        let ui = WatchUI(app: app, test: self)
        kickoffToHalfPrompt(ui, "halftime")
        endHalf(ui, "halftime")
        ui.wait("futbol.break")
        ui.hold("futbol.break")
        ui.shot("halftime-match-menu")
        ui.menu("end_match")
        ui.confirm()
        ui.wait("futbol.summary")
        ui.shot("halftime-summary")
        ui.action()
        ui.menu("resume")
        ui.wait("futbol.break")
        ui.shot("halftime-resumed")
        ui.hold("futbol.break")
        ui.menu("end_match")
        ui.confirm()
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
    }

    @MainActor
    func testFullTimeDecisionEndMatchResumeSave() {
        let app = WatchUI.demo(["-FutbolDemoKnockout"])
        launch(app)
        let ui = WatchUI(app: app, test: self)
        kickoffToHalfPrompt(ui, "full-time")
        endHalf(ui, "full-time")
        ui.action()
        ui.wait("futbol.datapage.0")
        ui.action()
        endHalf(ui, "full-time")
        ui.wait("futbol.break")
        ui.shot("full-time-break")
        ui.action()
        ui.wait("futbol.menu.extra_time", "Full-Time Decision not shown")
        ui.shot("full-time-decision")
        ui.menu("end_match")
        ui.wait("futbol.summary")
        ui.shot("full-time-summary")
        ui.action()
        ui.menu("resume")
        ui.wait("futbol.datapage.0")
        ui.shot("full-time-resumed")
        ui.action()
        endHalf(ui, "full-time")
        ui.action()
        ui.menu("end_match")
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
    }

    @MainActor
    func testShootoutEndResumeSave() {
        let app = WatchUI.demo(["-FutbolDemoKnockout"])
        launch(app)
        let ui = WatchUI(app: app, test: self)
        kickoffToHalfPrompt(ui, "shootout")
        endHalf(ui, "shootout")
        ui.action()
        ui.action()
        endHalf(ui, "shootout")
        ui.action()
        ui.menu("penalties")
        ui.wait("futbol.shootout")
        ui.tap("futbol.shootout", x: 0.25, y: 0.3)
        ui.tap("futbol.shootout", x: 0.75, y: 0.8)
        ui.shot("shootout-kicks")
        ui.action()
        ui.confirm()
        ui.wait("futbol.summary")
        ui.shot("shootout-summary")
        ui.action()
        ui.menu("resume")
        ui.wait("futbol.shootout")
        ui.shot("shootout-resumed")
        ui.action()
        ui.confirm()
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
    }
}
