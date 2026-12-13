import XCTest
/// Paired-simulator sync end to end, phone side (task 9.4, design "Sync end to end", request R3).
/// These tests run only as steps of `scripts/apple.sh sync-e2e`, in the order of
/// `apple/e2e.select` (docs/testing.md "Checkpoint 9.4"), between the watch steps of
/// `FutbolWatchUITests/SyncE2EUITests`; `ios-test` skips the class. Each step is its own
/// xcodebuild run, so the state carried between steps is the phone's match store (only
/// `testStartsEmpty` resets it) and the WatchConnectivity transfers that `wcd` holds while an app
/// is not running (S7 case B: a transfer to a closed phone app is delivered after its launch).
/// The rows are `futbol.row.<full id>` buttons (task 9.2); the Matches come from the watch, so
/// their ids are not known here and the checks count rows.
final class SyncE2EUITests: XCTestCase {
    /// S7 case B delivered within 45 s of the launch; the step timeout is 400 s.
    private static let deliveryTimeout: TimeInterval = 180
    override func setUp() {
        continueAfterFailure = false
    }
    @MainActor
    private func launch(reset: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = reset ? ["-FutbolResetStore"] : []
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30), "list not shown")
        return app
    }
    @MainActor
    private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.row.'"))
    }
    /// Polls until the list holds exactly `count` rows; fails with the count seen last.
    @MainActor
    private func waitForRows(_ app: XCUIApplication, _ count: Int, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = rows(app).count
        while seen != count && Date() < deadline {
            Thread.sleep(forTimeInterval: 2)
            seen = rows(app).count
        }
        XCTAssertEqual(seen, count, "rows after \(Int(timeout)) s (wcd shim loaded? watch Match saved?)")
    }
    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
    /// Opens the newest row (the top one) and checks the detail of a synced (not imported) Match.
    @MainActor
    private func openNewest(_ app: XCUIApplication, _ name: String) {
        let row = rows(app).element(boundBy: 0)
        XCTAssertTrue(row.exists)
        let label = row.label
        XCTAssertFalse(label.contains("Imported from Garmin"), "a synced Match carries no import marker: \(label)")
        shot(app, "\(name)-list")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail"].waitForExistence(timeout: 10), "detail not shown")
        XCTAssertFalse(app.staticTexts["Imported from Garmin"].exists)
        // The sync-e2e run plays no GPX route on the watch: either section is right.
        let route = app.descendants(matching: .any)["futbol.detail.route"]
        let noRoute = app.descendants(matching: .any)["futbol.detail.noroute"]
        var tries = 0
        while !route.exists && !noRoute.exists && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(route.exists || noRoute.exists, "route section not shown")
        shot(app, "\(name)-detail")
    }
    /// Step 1: an empty store; the app is closed afterwards, so the first watch save is queued
    /// by `wcd` until the next phone launch.
    @MainActor
    func testStartsEmpty() {
        let app = launch(reset: true)
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list.empty"].waitForExistence(timeout: 10))
        XCTAssertEqual(rows(app).count, 0)
        app.terminate()
    }
    /// Step 3, after the watch saved one Match: the phone receives it, lists it once and opens
    /// it. The ack goes back to the watch while this test runs (checked by the watch's
    /// `testSaveThenPhoneAck`), so the app stays open a little after the checks.
    @MainActor
    func testSavedMatchArrivesInTheList() {
        let app = launch()
        waitForRows(app, 1, timeout: Self.deliveryTimeout)
        openNewest(app, "e2e-first")
        Thread.sleep(forTimeInterval: 10)
    }
    /// Step 5, after the watch relaunched (it re-sends a record until its ack is in): a re-sent
    /// record is acked with no second write, so the list still has one row.
    @MainActor
    func testDuplicateKeepsOneRow() {
        let app = launch()
        Thread.sleep(forTimeInterval: 30)
        XCTAssertEqual(rows(app).count, 1, "a re-sent Match made a second row")
        shot(app, "e2e-duplicate-list")
        app.terminate()
    }
    /// Step 7, the offline case: the second Match was saved while the phone app was closed;
    /// after the relaunch it arrives as the second row.
    @MainActor
    func testSecondMatchArrivesAfterReconnect() {
        let app = launch()
        waitForRows(app, 2, timeout: Self.deliveryTimeout)
        openNewest(app, "e2e-second")
        Thread.sleep(forTimeInterval: 10)
    }
}
