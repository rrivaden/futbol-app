import XCTest

/// Placeholder: launches the iOS_Companion and checks the placeholder screen.
/// The list and detail screenshots arrive in task 9.3.
final class FutbolPhoneLaunchUITests: XCTestCase {
    @MainActor
    func testLaunchShowsPlaceholder() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["futbol.placeholder"].waitForExistence(timeout: 30))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "phone-placeholder"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
