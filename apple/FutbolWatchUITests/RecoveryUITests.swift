import XCTest

/// Scripted relaunch (task 8.7): the app is terminated during a Match and launched again, as
/// S6 tested recovery (the automatic relaunch after a kill stays on the real-watch checklist).
final class RecoveryUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// Leave no real Match behind, even when a test failed before its Discard (cycle 6 found a
    /// recovered Match left by a failed run): one launch with `-FutbolResetState`.
    override func tearDown() async throws {
        await MainActor.run {
            let app = XCUIApplication()
            app.launchArguments = ["-FutbolResetState"]
            app.launch()
            _ = app.descendants(matching: .any)["futbol.prematch"].waitForExistence(timeout: 20)
            app.terminate()
        }
        try await super.tearDown()
    }

    /// Demo mode has no workout: the relaunch takes the no-session path (Summary, stopped).
    @MainActor
    func testDemoRelaunchEndsTheMatchWithoutASession() {
        let first = WatchUI.demo()
        first.launch()
        let ui1 = WatchUI(app: first, test: self)
        ui1.wait("futbol.prematch")
        ui1.action()
        ui1.wait("futbol.datapage.0")
        first.terminate()

        let second = WatchUI.demo(reset: false)
        second.launch()
        let ui2 = WatchUI(app: second, test: self)
        ui2.wait("futbol.summary", "recovered Summary not shown")
        ui2.overlay("Match recovered")
        ui2.shot("recovery-demo-summary")
        ui2.action()
        ui2.menu("discard")
        ui2.confirm()
        ui2.wait("futbol.prematch")
    }

    /// A real workout (needs the one-time HealthKit grant): the relaunch adopts the running
    /// session and shows the recovered Playing screen.
    @MainActor
    func testRelaunchWithTheRunningSessionRecoversPlaying() {
        let first = XCUIApplication()
        first.launchArguments = ["-FutbolResetState"]
        first.launch()
        let ui1 = WatchUI(app: first, test: self)
        ui1.wait("futbol.prematch")
        ui1.action()
        ui1.wait("futbol.datapage.0", "kickoff failed: is the HealthKit grant given (docs/testing.md)?")
        first.terminate()

        let second = XCUIApplication()
        second.launch()
        let ui2 = WatchUI(app: second, test: self)
        ui2.wait("futbol.datapage.0", "recovered Playing screen not shown")
        ui2.overlay("Match recovered")
        ui2.shot("recovery-session-playing")
        // Leave no Match behind: Sideline, Stop, Discard.
        ui2.action()
        ui2.wait("futbol.sideline")
        ui2.tap("futbol.sideline", x: 0.75, y: 0.25)
        ui2.action()
        ui2.menu("discard")
        ui2.confirm()
        ui2.wait("futbol.prematch")
    }
}
