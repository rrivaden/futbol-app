import XCTest
/// Decision 3 C end to end, watch side (task 9.33, design "Settings editing from the phone" and
/// "Live match view"). These tests run only as steps of `scripts/apple.sh sync-e2e`, in the order
/// of `apple/e2e.select` (docs/testing.md "Checkpoint 9.33"), between the phone steps of
/// `FutbolPhoneUITests/D3cE2EUITests`; `watch-ui-test` skips the class.
///
/// Real Matches, not demo mode: demo mode builds no `WCSessionAdapter`, so no `SettingsInbox`
/// and no `LiveSender` (`AppServices.swift`); the real ones need the one-time HealthKit grant
/// (docs/testing.md). Half Length is read from PreMatch (`futbol.prematch.half`, "45 min × 2").
///
/// The steps form three requests, each within the E2E_BUDGET and none leaving a Match running
/// for the next one (Mac cycle 3):
/// - R-a: `testStartsAtDefaultHalfLength` (sets 45 on the watch), phone push of 30 with the app
///   closed, `testPushAppliedAtNextLaunch`, phone report and FIT import.
/// - R-b: `testStartMatchForPush` (sets 40 on the watch, whatever an earlier run left, then
///   kickoff), phone push of 35 during the Match, `testPushPendingDuringMatch` (still 40),
///   `testPushAppliedAfterDiscard` (35).
/// - R-c: `testLiveMatchWithGoals` in the background with the phone's live step.
///
/// Settings opens with a hold in PreMatch. Like the passing suites (`EndPathsUITests` waits for
/// `futbol.menu.settings`), the steps wait for menu rows (`futbol.menu.<id>`), not for the sheet's
/// container identifier, which watchOS does not expose (Mac cycle 2: "futbol.settings not shown").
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
    /// The text of a Settings row (label, value and child texts), as the phone suite reads its
    /// picker rows (be30036).
    @MainActor
    private func rowText(_ row: XCUIElement) -> String {
        guard row.exists else { return "(missing)" }
        let kids = row.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        return "\(row.label) | \((row.value as? String) ?? "") | \(kids)"
    }
    /// A hold on `screen` until the menu row `futbol.menu.<item>` shows, up to three holds. The
    /// simulator sometimes delivers the 1.2 s press as a 0.11 s tap (20261215-015911-1f7135f3,
    /// R-b step 3: "holds 0, last none, press tap 0.11 s", and the tap scored a goal); such a
    /// stray goal is harmless here, every Match of these steps is discarded.
    @MainActor
    private func holdForMenu(_ app: XCUIApplication, _ ui: WatchUI, _ screen: String, _ item: String) {
        let row = app.buttons["futbol.menu.\(item)"]
        var tries: [String] = []
        // "holds N, last ..." in the input diagnostics: N counts the holds the app received, so a
        // hold that opened the menu shows even when the row is below the screen (`ui.menu`
        // scrolls to it); hold again only when N did not grow.
        func holds() -> Int {
            let d = ui.inputDiagnostics
            guard d.hasPrefix("holds ") else { return -1 }
            return Int(d.dropFirst(6).prefix { $0.isNumber }) ?? -1
        }
        var opened = false
        for _ in 0..<3 {
            let before = holds()
            ui.hold(screen)
            opened = row.waitForExistence(timeout: 5) || holds() > before
            if opened { break }
            tries.append(ui.inputDiagnostics)
        }
        if !tries.isEmpty { note("d3c-hold-retry-\(item)", tries.joined(separator: "\n")) }
        XCTAssertTrue(opened, "no menu after \(tries.count) hold(s) on \(screen) (input: \(ui.inputDiagnostics))")
        ui.menu(item)
    }
    /// Kickoff from PreMatch; the Match is Playing on its first data page.
    @MainActor
    private func kickoff(_ ui: WatchUI) {
        ui.wait("futbol.prematch")
        ui.action()
        ui.wait("futbol.datapage.0", "kickoff failed: is the HealthKit grant given (docs/testing.md)?")
    }
    /// In PreMatch: hold, Settings, Half Length, `minutes`. The value list opens centred on the
    /// current value (`MenuList` focus), so it is dragged towards the target, then the other way
    /// if the first direction did not reach it (any leftover, 1 to 60 min).
    @MainActor
    private func setHalfOnWatch(_ app: XCUIApplication, _ ui: WatchUI, _ minutes: Int, current: String) {
        let row = app.buttons["futbol.menu.half_length"]
        ui.hold("futbol.prematch")
        if !row.waitForExistence(timeout: 10) {
            note("d3c-settings-retry", "no Half Length row after the first hold: \(ui.inputDiagnostics)")
            ui.hold("futbol.prematch")
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Settings not shown after a hold in PreMatch (input: \(ui.inputDiagnostics))")
        ui.menu("half_length")
        let anyChoice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.menu.choice.'")).firstMatch
        XCTAssertTrue(anyChoice.waitForExistence(timeout: 10), "Half Length list not shown")
        let choice = app.buttons["futbol.menu.choice.\(minutes)"]
        // Short drags (press, then move, no fling) of about two rows each. A swipe flings past
        // many rows (20261215-011219-1075529c: 45 shown once, never hittable, in 60 swipes), and
        // a 0.1 crown step took 5 s on the simulator without reaching 45 in 60 steps
        // (20261215-013011-40e3bdbb, step timed out).
        let later = (Int(current.prefix { $0.isNumber }) ?? 0) < minutes
        var steps = 0
        while !(choice.exists && choice.isHittable) && steps < 60 {
            // 20 drags towards the target, then back the other way.
            let towards = (steps < 20) == later
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towards ? 0.7 : 0.3))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towards ? 0.3 : 0.7))
            from.press(forDuration: 0.1, thenDragTo: to)
            steps += 1
        }
        if !(choice.exists && choice.isHittable) {
            let ids = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.menu.choice.'"))
                .allElementsBoundByIndex.map { "\($0.identifier)\($0.isHittable ? "" : "(not hittable)")" }
            note("d3c-choices-seen", "from \(current): " + ids.joined(separator: ", "))
            ui.shot("d3c-choices-\(minutes)")
        }
        XCTAssertTrue(choice.exists && choice.isHittable, "\(minutes) min not reached in the Half Length list (\(steps) drags)")
        choice.tap()
        Thread.sleep(forTimeInterval: 2)
    }
    /// From a reset launch: lets a context left by an earlier run arrive (it applies at
    /// activation, `appliedSeq` is 0 after the reset), then sets `minutes` on the watch if
    /// another value shows, and relaunches to check it held (a late context would show here).
    /// Returns the running app; the caller asserts the value.
    @MainActor
    private func ensureHalf(_ minutes: Int) -> (XCUIApplication, WatchUI) {
        var (app, ui) = launch(reset: true)
        ui.wait("futbol.prematch")
        var seen: [String] = []
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: 10)
            let before = halfText(ui)
            seen.append(before)
            if before.hasPrefix("\(minutes) min") { break }
            setHalfOnWatch(app, ui, minutes, current: before)
            app.terminate()
            (app, ui) = launch(reset: false)
            ui.wait("futbol.prematch")
        }
        note("d3c-half-before", seen.joined(separator: " -> "))
        return (app, ui)
    }
    /// R-a step 1 (watch): Half Length 45 min, whatever an earlier run left (set on the watch if
    /// needed). Ends with the watch app terminated, so the next phone step pushes to a closed
    /// Watch_App.
    @MainActor
    func testStartsAtDefaultHalfLength() {
        let (app, ui) = ensureHalf(45)
        let seen = waitForHalf(ui, 45, timeout: 10)
        ui.shot("d3c-start-45")
        XCTAssertTrue(seen.hasPrefix("45 min"), "Half Length is \(seen), expected 45 min")
        // The launch reported 45 to the phone; give the context a moment, then close the app.
        Thread.sleep(forTimeInterval: 5)
        app.terminate()
    }
    /// R-a step 3 (watch), after the phone pushed 30 min while the Watch_App was closed: the
    /// push is applied at this launch (received at activation, idle PreMatch) and reported.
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
    /// R-b step 1 (watch): Half Length set to 40 min on the watch (independent of R-a's 30),
    /// reported to the phone, then a real Match starts and the test ends with it Playing. Whether
    /// or not the runner leaves the app running, the Match is in the journal and the HealthKit
    /// session runs.
    @MainActor
    func testStartMatchForPush() {
        let (_, ui) = ensureHalf(40)
        let seen = waitForHalf(ui, 40, timeout: 10)
        XCTAssertTrue(seen.hasPrefix("40 min"), "Half Length is \(seen) before the Match, expected 40 min")
        // Let the report of 40 reach the phone before kickoff.
        Thread.sleep(forTimeInterval: 5)
        kickoff(ui)
        ui.shot("d3c-match-started")
    }
    /// R-b step 3 (watch), after the phone pushed 35 min during the Match: the relaunch recovers
    /// the Match; the push arrives (at activation, or earlier if the app stayed running) and is
    /// kept pending: the Settings list in the Match Menu still shows 40 min after 20 s.
    @MainActor
    func testPushPendingDuringMatch() {
        let (app, ui) = launch(reset: false)
        ui.wait("futbol.datapage.0", "the Match was not recovered in Playing")
        Thread.sleep(forTimeInterval: 20)
        holdForMenu(app, ui, "futbol.datapage.0", "settings")
        let row = app.buttons["futbol.menu.half_length"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Half Length row not shown (input: \(ui.inputDiagnostics))")
        let text = rowText(row)
        note("d3c-pending-row", text)
        ui.shot("d3c-pending-settings")
        XCTAssertTrue(text.contains("40 min"), "Half Length changed during the Match: \(text)")
        XCTAssertFalse(text.contains("35 min"), "the push applied during the Match: \(text)")
    }
    /// R-b step 4 (watch): the relaunch recovers the Match again; End half, End match, Discard;
    /// at PreMatch the pending 35 min is applied (and reported).
    @MainActor
    func testPushAppliedAfterDiscard() {
        let (app, ui) = launch(reset: false)
        ui.wait("futbol.datapage.0", "the Match was not recovered in Playing")
        holdForMenu(app, ui, "futbol.datapage.0", "end_half")
        ui.confirm()
        ui.wait("futbol.break")
        holdForMenu(app, ui, "futbol.break", "end_match")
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
    /// R-c live step (watch, run in the background with `bgwatch:` while the phone's live screen
    /// is open): a real Match from a reset launch (any Half Length); goals for home on each
    /// host-clock second that is a multiple of 20, from 45 s after kickoff, three in all, so the
    /// phone can tell each goal's time from the host clock (both simulators share it). The 45 s
    /// let the phone step (started right after this one, it opens the live screen at once and
    /// keeps it open) have the screen open and its lease at the watch before the first goal
    /// (Mac cycle 5; 20261215-023910-4af5b549 had no status at all). The Match
    /// keeps running 100 s after the last goal (the phone closes the screen in that time), then
    /// it is discarded so the next run starts from PreMatch.
    @MainActor
    func testLiveMatchWithGoals() {
        let (app, ui) = launch(reset: true)
        kickoff(ui)
        let page = ui.element("futbol.datapage.0")
        var goals: [String] = []
        let kicked = Date().timeIntervalSince1970
        var next = (kicked + 45) / 20
        next = next.rounded(.up) * 20
        for _ in 0..<3 {
            while Date().timeIntervalSince1970 < next { Thread.sleep(forTimeInterval: 0.05) }
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
            goals.append(String(format: "%.2f (target %.0f)", Date().timeIntervalSince1970, next))
            next += 20
        }
        note("d3c-live-goals", String(format: "kickoff %.2f\n", kicked) + goals.joined(separator: "\n") + "\n" + ui.inputDiagnostics)
        ui.shot("d3c-live-goals")
        let home = ui.element("futbol.score.home")
        XCTAssertTrue(home.exists && home.label.contains("3"), "home score after three taps: \(home.exists ? home.label : "(missing)")")
        Thread.sleep(forTimeInterval: 100)
        holdForMenu(app, ui, "futbol.datapage.0", "end_half")
        ui.confirm()
        ui.wait("futbol.break")
        holdForMenu(app, ui, "futbol.break", "end_match")
        ui.confirm()
        ui.wait("futbol.summary")
        ui.action()
        ui.menu("discard")
        ui.confirm()
        ui.wait("futbol.prematch")
    }
}
