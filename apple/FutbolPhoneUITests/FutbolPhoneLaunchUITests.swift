import XCTest

/// Launches the iOS_Companion and checks the match list is shown (task 9.2). The seeded list
/// and detail screenshots arrive in task 9.3.
final class FutbolPhoneLaunchUITests: XCTestCase {
    @MainActor
    func testLaunchShowsMatchList() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.navigationBars["Matches"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "phone-list"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
