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
        // A watchOS List creates off-screen rows only when scrolled to: swipe up and look again.
        var found = b.waitForExistence(timeout: Self.timeout)
        var swipes = 0
        while !found && swipes < 3 {
            app.swipeUp()
            swipes += 1
            found = b.waitForExistence(timeout: 3)
        }
        if !found {
            XCTFail("menu item \(id) not shown (input: \(inputDiagnostics))", file: file, line: line)
            return
        }
        if !b.isHittable { app.swipeUp() }
        b.tap()
    }

    /// The confirmation dialog's confirm button. watchOS drops the identifier
    /// `futbol.confirm.yes` on `confirmationDialog` buttons, so the button is found by its label
    /// (watch-ui-redesign: "Discard" or "End ...", formerly "✓"), leaving out the identified rows
    /// and the Action_Bar still in the hierarchy behind the dialog.
    func confirm(file: StaticString = #filePath, line: UInt = #line) {
        var b = app.buttons["futbol.confirm.yes"]
        if !b.waitForExistence(timeout: 5) {
            let byLabel = NSPredicate(format: "identifier == '' AND (label == 'Discard' OR label BEGINSWITH 'End ' OR label == '✓')")
            b = app.buttons.matching(byLabel).firstMatch
        }
        XCTAssertTrue(b.waitForExistence(timeout: Self.timeout), "confirmation not shown", file: file, line: line)
        b.tap()
    }

    /// The debug label `futbol.debug.input` (holds received, last result, overlays).
    var inputDiagnostics: String {
        let d = app.staticTexts["futbol.debug.input"]
        return d.exists ? d.label : "(label missing)"
    }

    /// The hold count N of `futbol.debug.input` ("holds N, last ..."): the holds the app
    /// received, whatever it did with them. -1 when the label is missing or unreadable.
    var holdsReceived: Int {
        let d = inputDiagnostics
        guard d.hasPrefix("holds ") else { return -1 }
        return Int(d.dropFirst(6).prefix { $0.isNumber }) ?? -1
    }

    /// A 1.2 s press on a screen, pressed again (up to three presses) while the app's hold
    /// count does not grow. The simulator sometimes delivers the press as a short tap
    /// (20261215-015911-1f7135f3 "press tap 0.11 s", 20261215-033238-51187041 "press tap
    /// 0.68 s"); the app then counts no hold. A press the app counted, or one after which a
    /// menu row shows, is never repeated, so no second hold lands on an open menu. Each missed
    /// press reached the app as a tap: in Playing that tap may score a goal (callers only
    /// assert menus after it, or discard the Match). Without a readable count there is no
    /// retry (one press, as before).
    /// Keeps `futbol.debug.input` after every press (how the app received it: "hold timer",
    /// "hold from tap", or "tap") as a text attachment, also when the test passes.
    @discardableResult
    func hold(_ id: String) -> Bool {
        let screen = wait(id)
        var received = false
        for attempt in 1...3 {
            let before = holdsReceived
            screen.press(forDuration: 1.2)
            // The label updates on the next redraw; give it a moment.
            // A menu row or an unreadable label (a sheet over the label) counts as received:
            // only a readable count that did not grow means the press reached the app as a tap.
            let anyMenu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'futbol.menu.'")).firstMatch
            func got() -> Bool {
                let now = holdsReceived
                return before < 0 || now < 0 || now > before || anyMenu.exists
            }
            let deadline = Date().addingTimeInterval(3)
            received = got()
            while !received && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.3)
                received = got()
            }
            let a = XCTAttachment(string: "hold \(attempt) on \(id): \(inputDiagnostics)")
            a.name = "hold-input-\(id)"
            a.lifetime = .keepAlways
            test.add(a)
            if received || !element(id).exists { break }
        }
        return received
    }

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

    /// An overlay (toast or banner) with this text appears: the banner itself, or, because a
    /// toast may be gone before the test looks, the debug label of recent overlay texts.
    func overlay(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        if app.staticTexts[text].waitForExistence(timeout: 2) { return }
        let d = app.staticTexts["futbol.debug.lastOverlay"]
        let deadline = Date().addingTimeInterval(Self.timeout)
        while Date() < deadline {
            if d.exists && d.label.split(separator: "|").contains(Substring(text)) { return }
            if app.staticTexts[text].exists { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        let seen = d.exists ? d.label : "(label missing)"
        XCTFail("overlay \"\(text)\" not shown (recent overlays: \(seen))", file: file, line: line)
    }

    static func demo(_ extra: [String] = [], reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FutbolDemoManual"] + (reset ? ["-FutbolDemoReset"] : []) + extra
        return app
    }
}
