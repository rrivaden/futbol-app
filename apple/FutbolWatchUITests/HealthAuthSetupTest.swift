import XCTest

/// Design "HealthKit authorization in tests" (task 8.10): run first by `scripts/apple.sh
/// watch-test` and `watch-ui-test`. It only reads the workout sharing status the debug label
/// `futbol.debug.healthAuth` shows; the grant itself is the one-time manual step in
/// docs/testing.md "Watch_App tests (phase 8)" (S6: XCUITest cannot accept the sheet).
final class HealthAuthSetupTest: XCTestCase {
    @MainActor
    func testHealthKitAuthorizationIsGranted() {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolResetState"]
        app.launch()
        let label = app.staticTexts["futbol.debug.healthAuth"]
        XCTAssertTrue(label.waitForExistence(timeout: 30), "PreMatch debug label futbol.debug.healthAuth not found")
        let status = label.label
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "health-auth-\(status)"
        shot.lifetime = .keepAlways
        add(shot)
        if status != "sharingAuthorized" {
            XCTFail("HealthKit authorization not granted: see docs/testing.md (status \(status))")
        }
        app.terminate()
    }
}
