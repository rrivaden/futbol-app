import XCTest
/// Requirement 16.2, demo-mode part (task 10.4, parity G3, watchOS): a 2 x 45 + 2 x 15 min Match
/// with a 30-kick Shootout in demo mode ends in Save with no crash. `-FutbolDemoLong` (with the
/// manual demo of `WatchUI.demo`) sets Half Length 45, ET Length 15 and Knockout on in the demo
/// settings, and its fast demo clock (`DemoFastClock`) plays the Match time through the real app
/// at 1,200 times real time, one Core tick per demo second: a Period runs to its end plus 1 min of
/// stoppage, Halftime 15 min, an Extra-time break 5 min. Every intent goes through the UI as the
/// end-path tests do: the Action_Bar, the half prompt, the Full-Time Decision, 30 taps on the
/// Shootout quadrants (left home, right away; top scored, bottom missed), the end-Shootout
/// confirmation and Save. If the fast clock were slower than the waits below, the manual demo's
/// Primary_Action jump would end the Period instead (the Match stays 2 x 45 + 2 x 15 min); the
/// waits leave about five times the expected time. Expected runtime about 3 min.
final class LongDemoMatchUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }
    /// Set around the first `app.launch()`; `record(_:)` then keeps the issue back instead of
    /// failing the test (the launch retry of `EndPathsUITests`).
    private var firstLaunch = false
    private var droppedLaunchIssue: String?
    override func record(_ issue: XCTIssue) {
        if firstLaunch && droppedLaunchIssue == nil {
            droppedLaunchIssue = issue.compactDescription
            return
        }
        super.record(issue)
    }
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
    /// Lets `seconds` of real time pass while the fast clock plays Match time.
    private func pass(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
    /// Waits for the Period to run out, then ends it through the half prompt.
    @MainActor
    private func playPeriod(_ ui: WatchUI, _ name: String, wait seconds: TimeInterval) {
        ui.wait("futbol.datapage.0", "\(name): not Playing")
        pass(seconds)
        ui.shot("long-\(name)-due")
        ui.action()
        ui.wait("futbol.menu.end_half", "\(name): half prompt not shown")
        ui.menu("end_half")
        ui.confirm()
    }
    /// A break (Halftime or an Extra-time break): wait, then the Action_Bar starts the next Period.
    @MainActor
    private func breakThenKickoff(_ ui: WatchUI, _ name: String, wait seconds: TimeInterval) {
        ui.wait("futbol.break", "\(name): break not shown")
        pass(seconds)
        ui.shot("long-\(name)")
        ui.action()
    }
    @MainActor
    func testTwoBy45PlusEtAndThirtyKickShootout() {
        let started = Date()
        let app = WatchUI.demo(["-FutbolDemoLong"])
        launch(app)
        let ui = WatchUI(app: app, test: self)
        ui.wait("futbol.prematch")
        ui.action()
        // 46 min of Match time is 2.3 s at 1,200 times real time; 16 min is 0.8 s.
        playPeriod(ui, "1st-half", wait: 12)
        breakThenKickoff(ui, "halftime", wait: 4)
        playPeriod(ui, "2nd-half", wait: 12)
        // Knockout on: Full time, then the Full-Time Decision.
        ui.wait("futbol.break", "full time not shown")
        ui.action()
        ui.wait("futbol.menu.extra_time", "Full-Time Decision not shown")
        ui.menu("extra_time")
        breakThenKickoff(ui, "et-break", wait: 2)
        playPeriod(ui, "et-1st-half", wait: 5)
        breakThenKickoff(ui, "et-halftime", wait: 2)
        playPeriod(ui, "et-2nd-half", wait: 5)
        ui.wait("futbol.break", "full time after Extra time not shown")
        ui.action()
        ui.menu("penalties")
        ui.wait("futbol.shootout", "Shootout not shown")
        // 30 kicks, 15 a team: home scores every kick, away scores all but the last, so the
        // Shootout is decided at kick 30 (15-14).
        for k in 0..<30 {
            let home = k % 2 == 0
            let scored = home || k != 29
            ui.tap("futbol.shootout", x: home ? 0.25 : 0.75, y: scored ? 0.3 : 0.8)
        }
        ui.shot("long-shootout-30-kicks")
        ui.action()
        ui.confirm()
        ui.wait("futbol.summary", "Summary not shown after the Shootout")
        ui.shot("long-summary")
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
        ui.wait("futbol.prematch", "PreMatch not shown after Save")
        ui.shot("long-saved")
        XCTAssertEqual(app.state, .runningForeground, "the app is no longer running (crash?)")
        let a = XCTAttachment(string: "long demo Match: \(Int(Date().timeIntervalSince(started))) s")
        a.name = "long-runtime"
        a.lifetime = .keepAlways
        add(a)
    }
}
