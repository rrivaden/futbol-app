import XCTest

/// Settings and live screens of the iOS_Companion (task 9.29, plan D11). The phone simulator is
/// paired with the watch simulator, whose last settings report (from the D3-C runs) arrived at
/// activation and replaced the seeded one (task 9.34), so every launch passes `-FutbolNoWatch`
/// and the screens are seeded through Debug launch arguments: `-FutbolSettingsReport`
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
        app.launchArguments = ["-FutbolResetStore", "-FutbolNoWatch"] + args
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

    /// The value a picker row shows. A `.navigationLink` picker is one button whose value (or
    /// merged label) holds the selected choice, not a separate static text (R2, task 9.3).
    @MainActor
    private func shows(_ app: XCUIApplication, _ key: String, _ text: String) -> Bool {
        let row = app.descendants(matching: .any).matching(identifier: "futbol.settings.\(key)").firstMatch
        guard row.exists else { return false }
        return row.label.contains(text) || ((row.value as? String)?.contains(text) ?? false) || row.staticTexts[text].exists
    }
    @MainActor
    func testSettingsWithAReport() {
        let app = launch(["-FutbolSettingsReport", Self.report])
        open(app, "settings", "futbol.settings.halfLen")
        XCTAssertFalse(app.descendants(matching: .any)["futbol.settings.notConnected"].exists)
        XCTAssertTrue(shows(app, "halfLen", "40 min"), "halfLen")
        XCTAssertTrue(shows(app, "etLen", "10 min"), "etLen")
        XCTAssertTrue(shows(app, "maxHr", "190"), "maxHr")
        XCTAssertTrue(app.switches["futbol.settings.knockout"].exists)
        shot(app, "phone-settings-report")
    }

    @MainActor
    func testSettingsWatchNotConnected() {
        let app = launch([])
        open(app, "settings", "futbol.settings.halfLen")
        XCTAssertTrue(app.staticTexts["futbol.settings.notConnected"].exists)
        XCTAssertTrue(app.staticTexts["Watch not connected"].exists)
        XCTAssertTrue(shows(app, "halfLen", "45 min"), "defaults are shown")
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
