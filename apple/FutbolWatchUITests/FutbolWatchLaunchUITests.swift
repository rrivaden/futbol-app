import XCTest

/// Placeholder: launches the Watch_App and checks the placeholder screen.
/// `HealthAuthSetupTest` and the demo-mode end paths arrive in task 8.10.
final class FutbolWatchLaunchUITests: XCTestCase {
    @MainActor
    func testLaunchShowsPlaceholder() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["futbol.placeholder"].waitForExistence(timeout: 30))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "watch-placeholder"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
