import XCTest
/// Decision 3 C end to end, phone side (task 9.33, design "Settings editing from the phone",
/// "Live match view", "FIT import"). These tests run only as steps of `scripts/apple.sh
/// sync-e2e`, in the order of `apple/e2e.select` (docs/testing.md "Checkpoint 9.33"), between
/// the watch steps of `FutbolWatchUITests/D3cE2EUITests`, in three requests R-a, R-b and R-c
/// (listed there); `ios-test` skips the class. Every step launches the phone app itself before
/// it waits for anything (S7: the simulator does not wake it).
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
    /// The Half Length row: a `.navigationLink` picker is one button (be30036), so the button is
    /// taken first, any element with the identifier otherwise.
    @MainActor
    private func row(_ app: XCUIApplication, _ key: String) -> XCUIElement {
        let b = app.buttons["futbol.settings.\(key)"]
        return b.exists ? b : app.descendants(matching: .any).matching(identifier: "futbol.settings.\(key)").firstMatch
    }
    /// The text a settings picker row shows: its label, value and child texts (be30036: the
    /// selected choice is the row's value or merged label, not a separate static text).
    @MainActor
    private func rowText(_ app: XCUIApplication, _ key: String) -> String {
        let r = row(app, key)
        guard r.exists else { return "(missing)" }
        let kids = r.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        return "\(r.label) | \((r.value as? String) ?? "") | \(kids)"
    }
    /// One choice in the open Half Length list. The list (1 to 60 min) is lazy: rows below the
    /// screen do not exist until scrolled to (Mac cycle 2: "30 min" was never found), so it is
    /// swiped up towards the choice, then back down if it was passed.
    @MainActor
    private func pick(_ app: XCUIApplication, _ minutes: Int) {
        let r = row(app, "halfLen")
        r.tap()
        // The list replaced the Settings screen once the Knockout switch is gone.
        let knockout = app.switches["futbol.settings.knockout"]
        let gone = Date().addingTimeInterval(10)
        while knockout.exists && Date() < gone { usleep(200_000) }
        XCTAssertFalse(knockout.exists, "Half Length list not shown (Settings still open)")
        let byLabel = NSPredicate(format: "label == %@", "\(minutes) min")
        func find() -> XCUIElement? {
            for q in [app.buttons, app.cells, app.staticTexts] {
                let e = q.matching(byLabel).firstMatch
                if e.exists { return e }
            }
            return nil
        }
        var swipes = 0
        var found = find()
        while !(found?.isHittable ?? false) && swipes < 30 {
            if swipes < 15 { app.swipeUp() } else { app.swipeDown() }
            swipes += 1
            found = find()
        }
        guard let choice = found, choice.isHittable else {
            shot(app, "d3c-phone-list-\(minutes)")
            XCTFail("\(minutes) min not found in the Half Length list (\(swipes) swipes)")
            return
        }
        choice.tap()
        // The navigationLink picker goes back to Settings after a choice; go back by hand if not.
        if !knockout.waitForExistence(timeout: 5) {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(knockout.waitForExistence(timeout: 10), "settings not shown after the choice")
    }
    /// Half Length edited in the Settings screen. When the row already shows `minutes` (a report
    /// or push left by an earlier run), another value is chosen first, so the edit is a change
    /// and goes out as a new push.
    @MainActor
    private func setHalfLength(_ app: XCUIApplication, _ minutes: Int) {
        if rowText(app, "halfLen").contains("\(minutes) min") {
            pick(app, minutes == 60 ? 59 : minutes + 1)
        }
        pick(app, minutes)
        // The row refreshes from the push on top of the report.
        let deadline = Date().addingTimeInterval(10)
        while !rowText(app, "halfLen").contains("\(minutes) min") && Date() < deadline { usleep(200_000) }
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
    /// R-a step 2, the Watch_App closed (watch step 1 terminated it): Half Length 30 min is pushed.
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
    /// R-a step 4, after the watch applied 30 min at its launch: the report reaches the phone. The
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
    /// R-b step 2, while the watch's Match runs (R-b watch step 1 set 40 min and reported it):
    /// Half Length 35 min is pushed. The app stays open 20 s, so a running Watch_App receives it
    /// at once.
    @MainActor
    func testPushDuringMatch() {
        let app = launch()
        openSettings(app)
        let reported = waitForReport(app, 40, timeout: 30)
        note("d3c-phone-before-35", "report 40 seen: \(reported); row \(rowText(app, "halfLen"))")
        setHalfLength(app, 35)
        shot(app, "d3c-phone-pushed-35")
        Thread.sleep(forTimeInterval: 20)
    }
    /// R-c teardown, also after a failed check: the live screen is closed (LiveClient.stop sends
    /// close and logs "Futbol.Live closed"), then the app stays active and reachable 45 s while
    /// the watch's Match still runs, so sync-e2e can see in the phone log whether statuses keep
    /// arriving (task 9.33 stream-stop check, scripts/lib/apple-live.sh: last rx at most 30 s
    /// after the last close). Mac cycle 4 (20261215-022511-2e1f83e0) stopped at a failed check
    /// with the screen open, so the phase was not measured.
    override func tearDown() async throws {
        if name.contains("testLiveStatusAndGoals") {
            await MainActor.run {
                let app = XCUIApplication()
                let clock = app.descendants(matching: .any)["futbol.live.clock"]
                var closed = "screen not open"
                if app.state == .runningForeground && clock.exists {
                    app.navigationBars.buttons.element(boundBy: 0).tap()
                    let ok = app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 10)
                    closed = ok ? "closed" : "back tapped, list not shown"
                }
                // In the xcodebuild log (no attachment: the closure must not capture the test case).
                print("d3c-live-teardown: \(closed) at \(String(format: "%.2f", Date().timeIntervalSince1970)); 45 s wait")
                Thread.sleep(forTimeInterval: 45)
            }
        }
        try await super.tearDown()
    }
    /// R-c, alongside the background watch step `testLiveMatchWithGoals`: the live screen is
    /// opened at once and kept open, so it is open before the watch's Match starts (the watch
    /// step scores its first goal 45 s or more after kickoff); it is opened again only when no
    /// status came within 15 s of an open (LiveClient renews the lease every 10 s while open).
    /// The first status must come within 150 s (the step stays under E2E_STEP_TIMEOUT, 400 s). Each goal is then timed from the host clock:
    /// the watch scores on host-clock multiples of 20 s (both simulators share it), so a goal
    /// shown at host time t was scored at floor(t / 20) * 20. The teardown closes the screen.
    @MainActor
    func testLiveStatusAndGoals() {
        let app = launch()
        let period = app.staticTexts["futbol.live.period"]
        let nc = app.staticTexts["futbol.live.notConnected"]
        let clock = app.descendants(matching: .any)["futbol.live.clock"]
        let started = Date()
        var first: TimeInterval?
        var sinceOpen: TimeInterval = 0
        var opens = 0
        var openedAt: [String] = []
        let until = started.addingTimeInterval(150)
        while first == nil && Date() < until {
            if !clock.exists {
                app.buttons["futbol.toolbar.live"].tap()
                XCTAssertTrue(clock.waitForExistence(timeout: 10), "live screen not shown")
            }
            opens += 1
            let opened = Date()
            openedAt.append(String(format: "%.2f", opened.timeIntervalSince1970))
            while Date().timeIntervalSince(opened) < 15 && Date() < until {
                if period.exists && !nc.exists {
                    first = Date().timeIntervalSince(started)
                    sinceOpen = Date().timeIntervalSince(opened)
                    break
                }
                usleep(100_000)
            }
            if first == nil && Date() < until {
                app.navigationBars.buttons.element(boundBy: 0).tap()
                _ = app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1)
            }
        }
        guard let first else {
            shot(app, "d3c-live-none")
            note("d3c-live", "no status; opens \(opens) at " + openedAt.joined(separator: ", "))
            XCTFail("no live status in 150 s (\(opens) open(s); see watch-live.log)")
            return
        }
        shot(app, "d3c-live-first")
        let score = app.staticTexts["futbol.live.score"]
        func home() -> Int? { score.exists ? Int(score.label.split(separator: " ").first ?? "") : nil }
        var last = home() ?? 0
        let atFirst = last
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
        let text = "first status \(String(format: "%.1f", first)) s after the step began, "
            + "\(String(format: "%.1f", sinceOpen)) s after open \(opens) (opens at \(openedAt.joined(separator: ", "))); "
            + "home \(atFirst) at the first status; goals seen \(delays.count), "
            + "delays after the scoring second " + delays.map { String(format: "%.2f", $0) }.joined(separator: ", ")
            + " s; score \(score.exists ? score.label : "(missing)")"
        note("d3c-live", text)
        XCTAssertFalse(delays.isEmpty, "no goal shown: \(text)")
        // WatchConnectivity messages between the simulators take seconds (spike S7: watch → phone
        // round trip 2.9 s, phone → watch 8.1 s), so "at once" cannot be timed to 5 s here:
        // 20261215-022511-2e1f83e0 showed goals 3.47, 7.03 and 8.77 s after the scoring second
        // (phone rx 2.8 to 6.8 s after the watch's taps). The immediate send is proven by
        // LiveSenderTests.testAGoalIsSentImmediately and on Android (D3cE2eTest, task 6.34); this
        // step records the delays and only checks each goal arrived within 12 s.
        XCTAssertTrue(delays.allSatisfy { $0 <= 12 }, "a goal took more than 12 s: \(text)")
    }
}
