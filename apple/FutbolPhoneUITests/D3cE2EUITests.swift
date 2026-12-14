import XCTest
/// Decision 3 C end to end, phone side (task 9.33, design "Settings editing from the phone",
/// "Live match view", "FIT import"). These tests run only as steps of `scripts/apple.sh
/// sync-e2e`, in the order of `apple/e2e.select` (docs/testing.md "Checkpoint 9.33"), between
/// the watch steps of `FutbolWatchUITests/D3cE2EUITests`; `ios-test` skips the class. Every step
/// launches the phone app itself before it waits for anything (S7: the simulator does not wake it).
final class D3cE2EUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }
    @MainActor
    private func launch(_ args: [String] = [], waitForList: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        if waitForList {
            XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30), "list not shown")
        }
        return app
    }
    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
    @MainActor
    private func note(_ name: String, _ text: String) {
        let a = XCTAttachment(string: text)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        app.buttons["futbol.toolbar.settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.settings.halfLen"].waitForExistence(timeout: 10), "settings not shown")
    }
    /// The text a settings picker row shows (label, value or a child text).
    @MainActor
    private func rowText(_ app: XCUIApplication, _ key: String) -> String {
        let row = app.descendants(matching: .any).matching(identifier: "futbol.settings.\(key)").firstMatch
        guard row.exists else { return "(missing)" }
        return "\(row.label) | \((row.value as? String) ?? "")"
    }
    /// Half Length edited in the Settings screen: the row opens its list, the choice is tapped.
    @MainActor
    private func setHalfLength(_ app: XCUIApplication, _ minutes: Int) {
        let row = app.descendants(matching: .any).matching(identifier: "futbol.settings.halfLen").firstMatch
        row.tap()
        let choice = app.buttons["\(minutes) min"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "Half Length list not shown")
        var swipes = 0
        while !choice.isHittable && swipes < 10 {
            app.swipeUp()
            swipes += 1
        }
        choice.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "settings not shown after the choice")
        XCTAssertTrue(rowText(app, "halfLen").contains("\(minutes) min"), "row shows \(rowText(app, "halfLen"))")
    }
    /// Polls the Settings screen (it refreshes from the watch's context every 5 s) until Half
    /// Length shows `minutes` and the watch counts as connected.
    @MainActor
    private func waitForReport(_ app: XCUIApplication, _ minutes: Int, timeout: TimeInterval) -> Bool {
        let nc = app.staticTexts["futbol.settings.notConnected"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !nc.exists && rowText(app, "halfLen").contains("\(minutes) min") { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }
    /// Step 2, the Watch_App closed (watch step 1 terminated it): Half Length 30 min is pushed.
    /// The store reset also drops any push left by an earlier run.
    @MainActor
    func testPushHalfLengthWatchClosed() {
        let app = launch(["-FutbolResetStore"])
        openSettings(app)
        // The report of watch step 1 (45 min) is the watch's last context.
        let reported = waitForReport(app, 45, timeout: 30)
        note("d3c-phone-before", "report 45 seen: \(reported); row \(rowText(app, "halfLen"))")
        setHalfLength(app, 30)
        shot(app, "d3c-phone-pushed-30")
        Thread.sleep(forTimeInterval: 10)
    }
    /// Step 4, after the watch applied 30 min at its launch: the report reaches the phone. The
    /// store reset clears the phone's push and report, so 30 min can only come from the watch's
    /// report. Then FIT_Import through `-FutbolImportFixture` (the real `FitImporter` and SDK).
    @MainActor
    func testReportShownThenFitImport() {
        let app = launch(["-FutbolResetStore", "-FutbolImportFixture", "regulation-score"], waitForList: false)
        let detail = app.descendants(matching: .any)["futbol.detail"]
        let toast = app.staticTexts["futbol.import.toast"]
        let deadline = Date().addingTimeInterval(45)
        while !detail.exists && !toast.exists && Date() < deadline { usleep(200_000) }
        XCTAssertTrue(detail.exists, "import did not open the detail: \(toast.exists ? toast.label : "no toast")")
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].exists, "no import marker in the detail")
        shot(app, "d3c-fit-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 10))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.row.'"))
        XCTAssertEqual(rows.count, 1, "one imported row expected")
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].exists, "no import marker in the list")
        shot(app, "d3c-fit-list")
        openSettings(app)
        let ok = waitForReport(app, 30, timeout: 60)
        shot(app, "d3c-phone-report-30")
        XCTAssertTrue(ok, "report with 30 min not shown: row \(rowText(app, "halfLen"))")
    }
    /// Step 6, while the watch's Match runs (watch step 5): Half Length 35 min is pushed. The
    /// app stays open 20 s, so a running Watch_App receives it at once.
    @MainActor
    func testPushDuringMatch() {
        let app = launch()
        openSettings(app)
        setHalfLength(app, 35)
        shot(app, "d3c-phone-pushed-35")
        Thread.sleep(forTimeInterval: 20)
    }
    /// Step 9, alongside the background watch step `testLiveMatchWithGoals`: the live screen
    /// gets a status within 12 s of opening while the Match runs (opened again every 15 s until
    /// the watch's Match is up), and each goal at once: the watch scores on host-clock multiples
    /// of 20 s, so a goal shown at host time t was scored at floor(t / 20) * 20.
    @MainActor
    func testLiveStatusAndGoals() {
        let app = launch()
        let period = app.staticTexts["futbol.live.period"]
        let nc = app.staticTexts["futbol.live.notConnected"]
        var latency: TimeInterval?
        var opens = 0
        let until = Date().addingTimeInterval(200)
        while latency == nil && Date() < until {
            app.buttons["futbol.toolbar.live"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["futbol.live.clock"].waitForExistence(timeout: 10))
            opens += 1
            let opened = Date()
            while Date().timeIntervalSince(opened) < 12 {
                if period.exists && !nc.exists { latency = Date().timeIntervalSince(opened); break }
                usleep(100_000)
            }
            if latency == nil {
                app.navigationBars.buttons.element(boundBy: 0).tap()
                Thread.sleep(forTimeInterval: 3)
            }
        }
        guard let latency else {
            shot(app, "d3c-live-none")
            XCTFail("no live status within 12 s of any of \(opens) opens in 200 s")
            return
        }
        shot(app, "d3c-live-first")
        let score = app.staticTexts["futbol.live.score"]
        func home() -> Int? { score.exists ? Int(score.label.split(separator: " ").first ?? "") : nil }
        var last = home() ?? 0
        var delays: [Double] = []
        let goalsUntil = Date().addingTimeInterval(110)
        while last < 3 && Date() < goalsUntil {
            if let h = home(), h > last {
                let t = Date().timeIntervalSince1970
                delays.append(t - (t / 20).rounded(.down) * 20)
                last = h
            }
            usleep(100_000)
        }
        shot(app, "d3c-live-goals")
        let text = "first status \(String(format: "%.1f", latency)) s after open \(opens); goals seen \(delays.count), "
            + "delays after the scoring second " + delays.map { String(format: "%.2f", $0) }.joined(separator: ", ")
            + " s; score \(score.exists ? score.label : "(missing)")"
        note("d3c-live", text)
        XCTAssertLessThanOrEqual(latency, 12, text)
        XCTAssertFalse(delays.isEmpty, "no goal shown: \(text)")
        // A goal sent with the 10 s cadence only would often arrive 5 s or more after it.
        XCTAssertTrue(delays.allSatisfy { $0 <= 5 }, "a goal was not shown at once: \(text)")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 10))
        // Task 9.33 stream-stop check: the app stays active (and reachable) for 45 s after the
        // close, while the watch match still runs, so sync-e2e can see in the phone log whether
        // statuses keep arriving (scripts/lib/apple-live.sh: last rx at most 30 s after close).
        Thread.sleep(forTimeInterval: 45)
    }
}
