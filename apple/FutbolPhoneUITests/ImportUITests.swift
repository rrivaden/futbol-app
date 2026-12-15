import XCTest
/// FIT_Import (task 9.31, plan D11): `-FutbolImportFixture <name>` feeds a bundled `.fit` through
/// the real `FitImporter` and FIT Swift SDK (only the system picker and the security scope are
/// bypassed). Until task 6.20 records the Garmin fixtures, `not-futbol.fit` exercises the path and
/// the recorded-fixture case is skipped; the import marker is shown with the seeded
/// `valid-imported-fit` record. Screenshots are kept attachments, inspected on the Build_Host.
final class ImportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }
    @MainActor
    /// [waitForList] false: a successful import opens the detail on top of the list, so the
    /// list is not in the hierarchy and the caller waits for the detail itself.
    private func launch(_ args: [String], waitForList: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolResetStore", "-FutbolNoWatch"] + args
        app.launch()
        if waitForList {
            XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30))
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
    func testNotFutbolFileShowsTheMessage() {
        let app = launch(["-FutbolImportFixture", "not-futbol"])
        let toast = app.staticTexts["futbol.import.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 15))
        XCTAssertEqual(toast.label, "Not a Futbol activity")
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list.empty"].exists)
        shot(app, "phone-import-notfutbol")
    }
    @MainActor
    func testCorruptFileShowsImportFailed() {
        let app = launch(["-FutbolImportFixture", "corrupt-crc"])
        let toast = app.staticTexts["futbol.import.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 15))
        XCTAssertEqual(toast.label, "Import failed")
    }
    /// The first recorded fixture (task 6.20) opens its detail and shows the marker in the list.
    @MainActor
    func testRecordedFixtureOpensTheMatch() throws {
        let app = launch(["-FutbolImportFixture", "regulation-score"], waitForList: false)
        let detail = app.descendants(matching: .any)["futbol.detail"]
        let toast = app.staticTexts["futbol.import.toast"]
        let deadline = Date().addingTimeInterval(45)
        while !detail.exists && !toast.exists && Date() < deadline { usleep(200_000) }
        if toast.exists { throw XCTSkip("regulation-score.fit not bundled yet (task 6.20): \(toast.label)") }
        XCTAssertTrue(detail.exists)
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].exists)
        shot(app, "phone-import-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].waitForExistence(timeout: 10))
        shot(app, "phone-import-list")
    }
    @MainActor
    func testImportedMarkerInListAndDetail() {
        let app = launch(["-FutbolSeed", "imported-fit"])
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].waitForExistence(timeout: 10))
        shot(app, "phone-import-marker-list")
        app.buttons["futbol.row.5e1d0c4a-0000-4000-8000-000000000005"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.detail"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Imported from Garmin"].exists)
        shot(app, "phone-import-marker-detail")
    }
}
