import XCTest

/// Settings and live screens of the iOS_Companion (task 9.29, plan D11). No watch is paired in
/// this run, so the screens are seeded through Debug launch arguments: `-FutbolSettingsReport`
/// (a report as the watch sends it) and `-FutbolLiveStatus` (a status built from the Core type in
/// `DebugLaunch`). Every launch starts with `-FutbolResetStore`. Screenshots are kept
/// attachments, inspected on the Build_Host; the assertions are on the accessibility tree.
final class SettingsLiveUITests: XCTestCase {
    /// A complete report (all 8 keys), the shape `SettingsPushCodec.encodeReport` writes.
    private static let report =
        #"{"schema":1,"kind":"report","appliedSeq":0,"values":{"halfLen":40,"numPeriods":2,"etLen":10,"knockout":true,"clockDown":false,"position":3,"scoreOn":true,"maxHr":190}}"#

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolResetStore"] + args
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["futbol.list"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func open(_ app: XCUIApplication, _ toolbar: String, _ screen: String) {
        app.buttons["futbol.toolbar.\(toolbar)"].tap()
        XCTAssertTrue(app.descendants(matching: .any)[screen].waitForExistence(timeout: 10))
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }

    @MainActor
    func testSettingsWithAReport() {
        let app = launch(["-FutbolSettingsReport", Self.report])
        open(app, "settings", "futbol.settings.halfLen")
        XCTAssertFalse(app.descendants(matching: .any)["futbol.settings.notConnected"].exists)
        XCTAssertTrue(app.staticTexts["40 min"].exists)
        XCTAssertTrue(app.staticTexts["10 min"].exists)
        XCTAssertTrue(app.staticTexts["190"].exists)
        XCTAssertTrue(app.switches["futbol.settings.knockout"].exists)
        shot(app, "phone-settings-report")
    }

    @MainActor
    func testSettingsWatchNotConnected() {
        let app = launch([])
        open(app, "settings", "futbol.settings.halfLen")
        XCTAssertTrue(app.staticTexts["futbol.settings.notConnected"].exists)
        XCTAssertTrue(app.staticTexts["Watch not connected"].exists)
        XCTAssertTrue(app.staticTexts["45 min"].exists, "defaults are shown")
        shot(app, "phone-settings-not-connected")
    }

    @MainActor
    private func live(_ name: String, period: String?) {
        let app = launch(["-FutbolLiveStatus", name])
        open(app, "live", "futbol.live.clock")
        if let period {
            XCTAssertTrue(app.staticTexts["futbol.live.period"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["futbol.live.period"].label, period)
            XCTAssertFalse(app.staticTexts["futbol.live.notConnected"].exists)
        } else {
            XCTAssertTrue(app.staticTexts["futbol.live.notConnected"].exists)
            XCTAssertEqual(app.staticTexts["futbol.live.notConnected"].label, "Watch not connected")
        }
        shot(app, "phone-live-\(name)")
    }

    @MainActor func testLivePlaying() { live("playing", period: "1H") }
    @MainActor func testLiveSideline() { live("sideline", period: "1H") }
    @MainActor func testLiveBreak() { live("break", period: "HALF TIME") }
    @MainActor func testLiveNotConnected() { live("none", period: nil) }
}
