import XCTest
/// Heat_Map section of the detail (task 9.30, plan D11): whole Match and one Period of
/// `valid-pitch-loop`, "No route" for the same record with its route stripped, and the imported
/// `valid-imported-fit` once. Each launch resets the store and seeds one record through
/// `-FutbolSeed`. The row is opened by the fixture's id: a record the paired watch simulator still
/// had queued can arrive over WatchConnectivity after the reset (task 9.34: a 1-Period watch record
/// was tapped instead of the import). Screenshots are kept attachments, inspected on the
/// Build_Host; the assertions are on the accessibility tree.
final class HeatMapUITests: XCTestCase {
    private static let pitchLoop = "5e1d0c4a-0000-4000-8000-000000000901"
    private static let pitchLoopNoRoute = "5e1d0c4a-0000-4000-8000-e00000000901"
    private static let imported = "5e1d0c4a-0000-4000-8000-000000000005"
    override func setUp() {
        continueAfterFailure = false
    }
    /// Launches with one seeded record and opens the detail of row `id`, scrolled to the heat map.
    @MainActor
    private func openDetail(_ seed: String, _ id: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolResetStore", "-FutbolNoWatch", "-FutbolSeed", seed]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30))
        // The `:noroute` copy has its own id (`DebugLaunch.noRouteId`).
        let row = app.buttons["futbol.row.\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail"].waitForExistence(timeout: 10))
        let selector = app.segmentedControls["futbol.heat.selector"]
        var tries = 0
        while !(selector.exists && selector.isHittable) && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(selector.isHittable)
        return app
    }
    @MainActor
    private func waitFor(_ app: XCUIApplication, _ id: String) {
        XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 10), id)
    }
    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
    @MainActor
    func testWholeMatch() {
        let app = openDetail("pitch-loop", Self.pitchLoop)
        let selector = app.segmentedControls["futbol.heat.selector"]
        XCTAssertTrue(selector.buttons["Whole match"].isSelected)
        XCTAssertTrue(selector.buttons["1st half"].exists)
        XCTAssertTrue(selector.buttons["2nd half"].exists)
        waitFor(app, "futbol.heat.canvas")
        XCTAssertFalse(app.descendants(matching: .any)["futbol.heat.noroute"].exists)
        shot(app, "phone-heat-whole")
    }
    @MainActor
    func testOnePeriod() {
        let app = openDetail("pitch-loop", Self.pitchLoop)
        let selector = app.segmentedControls["futbol.heat.selector"]
        selector.buttons["2nd half"].tap()
        XCTAssertTrue(selector.buttons["2nd half"].isSelected)
        waitFor(app, "futbol.heat.canvas")
        XCTAssertEqual(app.descendants(matching: .any)["futbol.heat.canvas"].label, "2nd half")
        shot(app, "phone-heat-period")
    }
    @MainActor
    func testNoRoute() {
        let app = openDetail("pitch-loop:noroute", Self.pitchLoopNoRoute)
        waitFor(app, "futbol.heat.noroute")
        XCTAssertFalse(app.descendants(matching: .any)["futbol.heat.canvas"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail.noroute"].exists, "route section too")
        shot(app, "phone-heat-noroute")
    }
    @MainActor
    func testImportedMatch() {
        let app = openDetail("imported-fit", Self.imported)
        let selector = app.segmentedControls["futbol.heat.selector"]
        XCTAssertEqual(selector.buttons.count, 5, "whole match and 4 Periods")
        let shown = app.descendants(matching: .any)["futbol.heat.canvas"].waitForExistence(timeout: 10)
            || app.descendants(matching: .any)["futbol.heat.noroute"].exists
        XCTAssertTrue(shown)
        shot(app, "phone-heat-imported")
    }
}
