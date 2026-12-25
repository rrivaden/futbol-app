import XCTest
/// Match list and detail screenshots (task 9.3, plan D11). Every launch resets the store; the
/// seeded records are `valid-regulation`, `valid-knockout-et-shootout`, `valid-imported-fit` and
/// `valid-regulation:noroute` (the same record with its route stripped and its own id, see
/// `DebugLaunch.noRouteId`). Rows are `futbol.row.<full id>`. Screenshots are kept attachments,
/// inspected on the Build_Host; the assertions are on the accessibility tree. Replaces the
/// task 9.2 placeholder `FutbolPhoneLaunchUITests`.
final class MatchScreensUITests: XCTestCase {
    private static let regulation = "5e1d0c4a-0000-4000-8000-000000000001"
    private static let knockout = "5e1d0c4a-0000-4000-8000-000000000002"
    private static let imported = "5e1d0c4a-0000-4000-8000-000000000005"
    private static let noRoute = "5e1d0c4a-0000-4000-8000-e00000000001"
    override func setUp() {
        continueAfterFailure = false
    }
    @MainActor
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolResetStore", "-FutbolNoWatch"] + extra
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30))
        return app
    }
    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
    /// Opens the row `futbol.row.<id>` and waits for the detail.
    @MainActor
    private func open(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["futbol.row.\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), id)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail"].waitForExistence(timeout: 10), id)
    }
    /// Scrolls the detail until `element` is on screen (the route section is below the summary).
    @MainActor
    private func scrollTo(_ app: XCUIApplication, _ element: XCUIElement) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }
    @MainActor
    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 10))
    }
    @MainActor
    func testEmptyList() {
        let app = launch([])
        XCTAssertTrue(app.navigationBars["Matches"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list.empty"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.row.'")).firstMatch.exists)
        shot(app, "phone-list-empty")
    }
    @MainActor
    func testListAndDetails() {
        let app = launch(["-FutbolSeed", "valid-regulation,valid-knockout-et-shootout,valid-imported-fit,valid-regulation:noroute"])
        for id in [Self.imported, Self.knockout, Self.regulation, Self.noRoute] {
            XCTAssertTrue(app.buttons["futbol.row.\(id)"].waitForExistence(timeout: 10), id)
        }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.row.'"))
        XCTAssertEqual(rows.count, 4)
        // Newest first: imported, knockout, then the two regulation records (equal start, by id).
        XCTAssertLessThan(app.buttons["futbol.row.\(Self.imported)"].frame.minY, app.buttons["futbol.row.\(Self.knockout)"].frame.minY)
        XCTAssertLessThan(app.buttons["futbol.row.\(Self.knockout)"].frame.minY, app.buttons["futbol.row.\(Self.regulation)"].frame.minY)
        XCTAssertLessThan(app.buttons["futbol.row.\(Self.regulation)"].frame.minY, app.buttons["futbol.row.\(Self.noRoute)"].frame.minY)
        // A Button merges its texts into its label; accept either form of the tree.
        func shows(_ id: String, _ text: String) -> Bool {
            let row = app.buttons["futbol.row.\(id)"]
            return row.label.contains(text) || row.staticTexts[text].exists
        }
        XCTAssertTrue(shows(Self.imported, "Imported from Garmin"))
        // Score line and Playing Time on one line (Requirement 10.1).
        XCTAssertTrue(shows(Self.imported, "1-1 (5-4 pen) \u{00B7} Play 123:00"))
        XCTAssertTrue(shows(Self.knockout, "2-2 (4-3 pen) \u{00B7} Play 120:00"))
        XCTAssertTrue(shows(Self.regulation, "2-1 \u{00B7} Play 83:00"))
        XCTAssertTrue(shows(Self.noRoute, "2-1 \u{00B7} Play 83:00"))
        for id in [Self.knockout, Self.regulation, Self.noRoute] {
            XCTAssertFalse(shows(id, "Imported from Garmin"), id)
        }
        shot(app, "phone-list-seeded")

        open(app, Self.regulation)
        let route = app.descendants(matching: .any)["futbol.detail.route"]
        XCTAssertTrue(route.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["futbol.detail.noroute"].exists)
        shot(app, "phone-detail-regulation")
        scrollTo(app, route)
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail.route.scale"].exists)
        shot(app, "phone-detail-regulation-route")
        back(app)

        open(app, Self.noRoute)
        let noRoute = app.descendants(matching: .any)["futbol.detail.noroute"]
        XCTAssertTrue(noRoute.waitForExistence(timeout: 10))
        XCTAssertEqual(noRoute.label, "No route")
        XCTAssertFalse(app.descendants(matching: .any)["futbol.detail.route"].exists)
        scrollTo(app, noRoute)
        shot(app, "phone-detail-noroute")
        back(app)

        open(app, Self.knockout)
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail.route"].waitForExistence(timeout: 10))
        shot(app, "phone-detail-knockout")
        back(app)

        open(app, Self.imported)
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].exists)
        shot(app, "phone-detail-imported")
    }
}
