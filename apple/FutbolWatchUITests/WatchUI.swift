import XCTest

/// Helpers over the Watch_App's `futbol.*` accessibility identifiers.
@MainActor
struct WatchUI {
    let app: XCUIApplication
    let test: XCTestCase
    static let timeout: TimeInterval = 20

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    @discardableResult
    func wait(_ id: String, _ what: String? = nil, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        XCTAssertTrue(e.waitForExistence(timeout: Self.timeout), what ?? "\(id) not shown", file: file, line: line)
        return e
    }

    /// The Action_Bar (Primary_Action).
    func action(file: StaticString = #filePath, line: UInt = #line) {
        let b = app.buttons["futbol.action"]
        XCTAssertTrue(b.waitForExistence(timeout: Self.timeout), "Action_Bar not shown", file: file, line: line)
        b.tap()
    }

    /// A menu row `futbol.menu.<id>`.
    func menu(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let b = app.buttons["futbol.menu.\(id)"]
        if !b.waitForExistence(timeout: Self.timeout) {
            XCTFail("menu item \(id) not shown", file: file, line: line)
            return
        }
        if !b.isHittable { app.swipeUp() }
        b.tap()
    }

    /// The confirmation dialog's ✓.
    func confirm(file: StaticString = #filePath, line: UInt = #line) {
        var b = app.buttons["futbol.confirm.yes"]
        if !b.waitForExistence(timeout: 5) { b = app.buttons["✓"] }
        XCTAssertTrue(b.waitForExistence(timeout: Self.timeout), "confirmation not shown", file: file, line: line)
        b.tap()
    }

    /// 0.8 s hold on a screen.
    func hold(_ id: String) { wait(id).press(forDuration: 1.2) }

    /// Tap at a normalised point of a screen (Sideline and Shootout quadrants).
    func tap(_ id: String, x: Double, y: Double) {
        wait(id).coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    /// A screenshot attachment kept in the result bundle.
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        test.add(a)
    }

    /// An overlay (toast or banner) with this text appears.
    func overlay(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = app.staticTexts[text]
        XCTAssertTrue(e.waitForExistence(timeout: Self.timeout), "overlay \"\(text)\" not shown", file: file, line: line)
    }

    static func demo(_ extra: [String] = [], reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolDemoManual"] + (reset ? ["-FutbolDemoReset"] : []) + extra
        return app
    }
}
