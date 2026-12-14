import XCTest
/// Decision 3 C end to end, watch side (task 9.33, design "Settings editing from the phone" and
/// "Live match view"). These tests run only as steps of `scripts/apple.sh sync-e2e`, in the order
/// of `apple/e2e.select` (docs/testing.md "Checkpoint 9.33"), between the phone steps of
/// `FutbolPhoneUITests/D3cE2EUITests`; `watch-ui-test` skips the class.
///
/// Real Matches, not demo mode: demo mode builds no `WCSessionAdapter`, so no `SettingsInbox`
/// and no `LiveSender` (`AppServices.swift`); the real ones need the one-time HealthKit grant
/// (docs/testing.md). Half Length is read from PreMatch (`futbol.prematch.half`, "45 min × 2").
/// The cases push 30 min (watch app closed) and then 35 min (during a Match), and the first step
/// sets 45 min on the watch when a run left another value, so each run starts from 45.
final class D3cE2EUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }
    @MainActor
    private func launch(reset: Bool) -> (XCUIApplication, WatchUI) {
        let app = XCUIApplication()
        app.launchArguments = reset ? ["-FutbolResetState"] : []
        app.launch()
        return (app, WatchUI(app: app, test: self))
    }
    @MainActor
    private func halfText(_ ui: WatchUI) -> String {
        let e = ui.element("futbol.prematch.half")
        return e.exists ? e.label : "(missing)"
    }
    /// Polls PreMatch until Half Length shows `minutes`; returns the last text seen.
    @MainActor
    private func waitForHalf(_ ui: WatchUI, _ minutes: Int, timeout: TimeInterval) -> String {
        ui.wait("futbol.prematch")
        let deadline = Date().addingTimeInterval(timeout)
        var seen = halfText(ui)
        while !seen.hasPrefix("\(minutes) min") && Date() < deadline {
            Thread.sleep(forTimeInterval: 1)
            seen = halfText(ui)
        }
        return seen
    }
    @MainActor
    private func note(_ name: String, _ text: String) {
        let a = XCTAttachment(string: text)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    /// Kickoff from PreMatch; the Match is Playing on its first data page.
    @MainActor
    private func kickoff(_ ui: WatchUI) {
        ui.wait("futbol.prematch")
        ui.action()
        ui.wait("futbol.datapage.0", "kickoff failed: is the HealthKit grant given (docs/testing.md)?")
    }
    /// Step 1 (watch): from a clean state, Half Length is 45 min; an earlier run's value is set
    /// back on the watch (Settings, Half Length, 45). Ends with the watch app terminated, so the
    /// next phone step pushes to a closed Watch_App.
    @MainActor
    func testStartsAtDefaultHalfLength() {
        var (app, ui) = launch(reset: true)
        ui.wait("futbol.prematch")
        // A context left by an earlier run arrives at activation; let it apply first.
        Thread.sleep(forTimeInterval: 10)
        let before = halfText(ui)
        note("d3c-half-before", before)
        if !before.hasPrefix("45 min") {
            ui.hold("futbol.prematch")
            ui.wait("futbol.settings")
            ui.menu("half_length")
            ui.wait("futbol.choices")
            let choice = app.buttons["futbol.menu.choice.45"]
            let up = (Int(before.prefix { $0.isNumber }) ?? 0) < 45
            var swipes = 0
            while !(choice.exists && choice.isHittable) && swipes < 12 {
                if up { app.swipeUp() } else { app.swipeDown() }
                swipes += 1
            }
            XCTAssertTrue(choice.isHittable, "45 min not reached in the Half Length list")
            choice.tap()
            Thread.sleep(forTimeInterval: 2)
            app.terminate()
            (app, ui) = launch(reset: false)
        }
        let seen = waitForHalf(ui, 45, timeout: 10)
        ui.shot("d3c-start-45")
        XCTAssertTrue(seen.hasPrefix("45 min"), "Half Length is \(seen), expected 45 min")
        // The launch reported 45 to the phone; give the context a moment, then close the app.
        Thread.sleep(forTimeInterval: 5)
        app.terminate()
    }
    /// Step 3 (watch), after the phone pushed 30 min while the Watch_App was closed: the push
    /// is applied at this launch (received at activation, idle PreMatch) and reported.
    @MainActor
    func testPushAppliedAtNextLaunch() {
        let (_, ui) = launch(reset: false)
        let started = Date()
        let seen = waitForHalf(ui, 30, timeout: 60)
        note("d3c-applied", "\(seen) after \(Int(Date().timeIntervalSince(started))) s")
        ui.shot("d3c-applied-30")
        XCTAssertTrue(seen.hasPrefix("30 min"), "Half Length is \(seen) after 60 s, expected the pushed 30 min")
        // The report leaves as the watch's application context; keep the app up a little.
        Thread.sleep(forTimeInterval: 10)
    }
    /// Step 5 (watch): a real Match starts and the test ends with it Playing. Whether or not the
    /// runner leaves the app running, the Match is in the journal and the HealthKit session runs.
    @MainActor
    func testStartMatchForPush() {
        let (_, ui) = launch(reset: true)
        XCTAssertTrue(waitForHalf(ui, 30, timeout: 10).hasPrefix("30 min"), "Half Length not 30 min before the Match")
        kickoff(ui)
        ui.shot("d3c-match-started")
    }
    /// Step 7 (watch), after the phone pushed 35 min during the Match: the relaunch recovers the
    /// Match; the push arrives (at activation, or earlier if the app stayed running) and is kept
    /// pending: the Settings list in the Match Menu still shows 30 min after 20 s.
    @MainActor
    func testPushPendingDuringMatch() {
        let (app, ui) = launch(reset: false)
        ui.wait("futbol.datapage.0", "the Match was not recovered in Playing")
        Thread.sleep(forTimeInterval: 20)
        ui.hold("futbol.datapage.0")
        ui.menu("settings")
        ui.wait("futbol.settings")
        let row = app.buttons["futbol.menu.half_length"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Half Length row not shown")
        note("d3c-pending-row", row.label)
        ui.shot("d3c-pending-settings")
        XCTAssertTrue(row.label.contains("30 min"), "Half Length changed during the Match: \(row.label)")
        XCTAssertFalse(row.label.contains("35 min"), "the push applied during the Match: \(row.label)")
    }
    /// Step 8 (watch): the relaunch recovers the Match again; End half, End match, Discard; at
    /// PreMatch the pending 35 min is applied (and reported).
    @MainActor
    func testPushAppliedAfterDiscard() {
        let (_, ui) = launch(reset: false)
        ui.wait("futbol.datapage.0", "the Match was not recovered in Playing")
        ui.hold("futbol.datapage.0")
        ui.menu("end_half")
        ui.confirm()
        ui.wait("futbol.break")
        ui.hold("futbol.break")
        ui.menu("end_match")
        ui.confirm()
        ui.wait("futbol.summary")
        ui.action()
        ui.menu("discard")
        ui.confirm()
        let seen = waitForHalf(ui, 35, timeout: 20)
        ui.shot("d3c-discarded-35")
        XCTAssertTrue(seen.hasPrefix("35 min"), "Half Length is \(seen) after Discard, expected the pending 35 min")
        Thread.sleep(forTimeInterval: 10)
    }
    /// Live step (watch, run in the background with `bgwatch:` while the phone's live screen is
    /// open): a real Match; goals for home on each host-clock second that is a multiple of 20,
    /// from 30 s after kickoff, three in all, so the phone can tell each goal's time from the
    /// host clock (both simulators share it). The Match keeps running 100 s after the last goal
    /// (the phone closes the screen in that time), then it is discarded so the next run starts
    /// from PreMatch.
    @MainActor
    func testLiveMatchWithGoals() {
        let (_, ui) = launch(reset: true)
        kickoff(ui)
        let page = ui.element("futbol.datapage.0")
        var goals: [String] = []
        var next = (Date().timeIntervalSince1970 + 30) / 20
        next = next.rounded(.up) * 20
        for _ in 0..<3 {
            while Date().timeIntervalSince1970 < next { Thread.sleep(forTimeInterval: 0.05) }
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            goals.append(String(format: "%.2f (target %.0f)", Date().timeIntervalSince1970, next))
            next += 20
        }
        note("d3c-live-goals", goals.joined(separator: "\n") + "\n" + ui.inputDiagnostics)
        ui.shot("d3c-live-goals")
        let home = ui.element("futbol.score.home")
        XCTAssertTrue(home.exists && home.label.contains("3"), "home score after three taps: \(home.exists ? home.label : "(missing)")")
        Thread.sleep(forTimeInterval: 100)
        ui.hold("futbol.datapage.0")
        ui.menu("end_half")
        ui.confirm()
        ui.wait("futbol.break")
        ui.hold("futbol.break")
        ui.menu("end_match")
        ui.confirm()
        ui.wait("futbol.summary")
        ui.action()
        ui.menu("discard")
        ui.confirm()
        ui.wait("futbol.prematch")
    }
}
