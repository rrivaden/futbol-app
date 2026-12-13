import XCTest
/// Paired-simulator sync end to end, watch side (task 9.4, design "Sync end to end", request R3).
/// These tests run only as steps of `scripts/apple.sh sync-e2e`, in the order of
/// `apple/e2e.select` (docs/testing.md "Checkpoint 9.4"), between the phone steps of
/// `FutbolPhoneUITests/SyncE2EUITests`; `watch-ui-test` skips the class.
///
/// The Matches are real (no `-FutbolDemoManual`): demo mode builds no `WCSessionAdapter` and no
/// `WatchSync` (`AppServices.swift`), so a demo save stays in the demo Outbox and never reaches
/// the phone. A real Match needs the one-time HealthKit grant (docs/testing.md), as
/// `RecoveryUITests.testRelaunchWithTheRunningSessionRecoversPlaying`. It is kept short: kickoff,
/// End half from the Match Menu, End match at Halftime, Save. `futbol.prematch.unsynced`
/// ("n not synced", `Screens.swift`) shows the Outbox: present after a save the phone has not
/// acked, gone once the ack is in.
final class SyncE2EUITests: XCTestCase {
    /// The ack is queued by the phone in the step before; delivery after the watch launch.
    private static let ackTimeout: TimeInterval = 120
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
    /// A short real Match from PreMatch to the saved PreMatch.
    @MainActor
    private func playAndSave(_ ui: WatchUI, _ name: String) {
        ui.wait("futbol.prematch")
        ui.action()
        ui.wait("futbol.datapage.0", "kickoff failed: is the HealthKit grant given (docs/testing.md)?")
        ui.hold("futbol.datapage.0")
        ui.menu("end_half")
        ui.confirm()
        ui.wait("futbol.break")
        ui.hold("futbol.break")
        ui.menu("end_match")
        ui.confirm()
        ui.wait("futbol.summary")
        ui.action()
        ui.menu("save")
        ui.overlay("Saved")
        ui.wait("futbol.prematch")
        ui.shot("\(name)-saved")
    }
    @MainActor
    private func unsyncedShown(_ ui: WatchUI) -> Bool {
        ui.element("futbol.prematch.unsynced").waitForExistence(timeout: 10)
    }
    /// Waits until `futbol.prematch.unsynced` is gone (the phone's ack removed the record).
    @MainActor
    private func waitForAck(_ ui: WatchUI, _ name: String) {
        ui.wait("futbol.prematch")
        let unsynced = ui.element("futbol.prematch.unsynced")
        let deadline = Date().addingTimeInterval(Self.ackTimeout)
        while unsynced.exists && Date() < deadline {
            Thread.sleep(forTimeInterval: 2)
        }
        ui.shot("\(name)-acked")
        XCTAssertFalse(unsynced.exists, "still \(unsynced.exists ? unsynced.label : "") after \(Int(Self.ackTimeout)) s")
    }
    /// Step 2: save the first Match while the phone app is closed (phone step 1 ended it);
    /// the record is pending.
    @MainActor
    func testSaveMatch() {
        let (_, ui) = launch(reset: true)
        playAndSave(ui, "e2e-first")
        XCTAssertTrue(unsyncedShown(ui), "no \"not synced\" line after the save (Outbox empty or the PreMatch variant without it)")
    }
    /// Step 4, after the phone listed the Match (phone step 3): relaunch with the Outbox kept;
    /// the phone's ack arrives and "not synced" disappears.
    @MainActor
    func testSaveThenPhoneAck() {
        let (_, ui) = launch(reset: false)
        waitForAck(ui, "e2e-first")
    }
    /// Step 6, the offline case: the phone app is closed (phone step 5 ended it). A second Match
    /// is saved and stays unsynced: no ack comes while the phone app is not running (S7 case B:
    /// the simulator does not wake it). The launch resets the state (the first Match was acked in
    /// step 4), so a Match left by an earlier failed run cannot block PreMatch.
    @MainActor
    func testSaveSecondMatchWhilePhoneClosed() {
        let (_, ui) = launch(reset: true)
        playAndSave(ui, "e2e-second")
        XCTAssertTrue(unsyncedShown(ui), "no \"not synced\" line after the second save")
        Thread.sleep(forTimeInterval: 30)
        XCTAssertTrue(ui.element("futbol.prematch.unsynced").exists, "acked while the phone app was closed")
        ui.shot("e2e-second-pending")
    }
    /// Step 8, after the phone listed the second Match (phone step 7): its ack arrives.
    @MainActor
    func testSecondMatchAcked() {
        let (_, ui) = launch(reset: false)
        waitForAck(ui, "e2e-second")
    }
}
