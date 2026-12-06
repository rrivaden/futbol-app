// Spike S6 (throwaway) UI tests. Results go to stdout as `S6 RESULT key=value`
// (run-s6.sh greps them from the xcodebuild log).
//
// HealthAuthSetupTest accepts the HealthKit sheet. On watchOS 27.2 the sheet is
// not in the app's element tree: Carousel (the watch's SpringBoard) hosts it
// (run 20261201-205532-da1b279f found "UIA.Health.WatchAuthSheet.ReviewButton"
// there). The test therefore reads element trees with `snapshot()` (which
// throws instead of failing the test), looks in the app, Carousel and a few
// candidate Health UI processes, and taps elements that the snapshot showed,
// with every tap wrapped in a non-strict XCTExpectFailure so a control that
// vanishes during an animation does not end the test.
//
// Safety rule: it never taps a close (X), Cancel or "Don't Allow" control, and
// it taps "Allow"/"Done" only after "Turn On All" was tapped on the current
// page or every switch it can see is on, because an answer without Workouts
// gives sharingDenied, which only an erase undoes.
import XCTest

func say(_ key: String, _ value: String) { print("S6 RESULT \(key)=\(value)") }

struct Node {
    let type: XCUIElement.ElementType
    let identifier: String
    let label: String
    let value: String
    let frame: CGRect
    let enabled: Bool
    var text: String { "\(identifier) \(label)".lowercased() }
}

func flatten(_ snap: XCUIElementSnapshot, depth: Int = 0, into out: inout [Node], dump: inout [String]) {
    let value = snap.value.map { "\($0)" } ?? ""
    out.append(Node(type: snap.elementType, identifier: snap.identifier, label: snap.label,
                    value: value, frame: snap.frame, enabled: snap.isEnabled))
    let pad = String(repeating: " ", count: min(depth, 20) * 2)
    let f = snap.frame
    dump.append("\(pad)type=\(snap.elementType.rawValue) id='\(snap.identifier)' label='\(snap.label)' value='\(value)' frame=(\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))) enabled=\(snap.isEnabled)")
    for child in snap.children { flatten(child, depth: depth + 1, into: &out, dump: &dump) }
}

final class HealthAuthSetupTest: XCTestCase {
    // Lowercased fragments matched against "identifier label".
    private let forbidden = ["don't allow", "dont allow", "dontallow", "don’t allow", "cancel", "close",
                             "dismiss", "deny", "not now", "notnow"]
    private let turnOnAllWords = ["turn on all", "turnonall", "allow all", "allowall", "turn all", "all categories"]
    private let advanceWords = ["review", "continue", "next"]
    private let confirmWords = ["allow", "done"]
    private var turnedOnAllPages = Set<String>()
    private var tapped: [String] = []
    private var lastDump: [String: String] = [:]

    override func setUp() {
        continueAfterFailure = true
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func isForbidden(_ n: Node) -> Bool {
        let t = n.text
        if forbidden.contains(where: { t.contains($0) }) { return true }
        let l = n.label.trimmingCharacters(in: .whitespaces).lowercased()
        return l == "x" || l == "xmark" || n.identifier.lowercased().contains("xmark")
    }

    private func matches(_ n: Node, _ words: [String]) -> Bool {
        let t = n.text
        return words.contains(where: { t.contains($0) })
    }

    /// Snapshot of `root` flattened, or nil if the process has no tree now.
    private func nodes(_ name: String, _ root: XCUIApplication) -> [Node]? {
        guard let snap = try? root.snapshot() else { return nil }
        var out: [Node] = []
        var dump: [String] = []
        flatten(snap, into: &out, dump: &dump)
        let text = dump.joined(separator: "\n")
        if lastDump[name] != text {
            lastDump[name] = text
            print("S6 TREE \(name) (\(out.count) nodes):\n\(String(text.prefix(8000)))\nS6 TREE END")
        }
        return out
    }

    /// The query for a node seen in a snapshot (identifier first, else label).
    private func element(_ root: XCUIApplication, _ n: Node) -> XCUIElement {
        let query = root.descendants(matching: n.type)
        if !n.identifier.isEmpty { return query.matching(identifier: n.identifier).firstMatch }
        return query.matching(NSPredicate(format: "label == %@", n.label)).firstMatch
    }

    private func tap(_ rootName: String, _ root: XCUIApplication, _ n: Node, _ what: String) -> String {
        let el = element(root, n)
        XCTExpectFailure("a sheet control may vanish during an animation", options: {
            let o = XCTExpectedFailure.Options()
            o.isStrict = false
            return o
        }()) {
            if el.exists { el.tap() }
        }
        let name = n.identifier.isEmpty ? n.label : n.identifier
        return "\(rootName):\(what)(\(name))"
    }

    /// One step on the sheet in `root`; returns what it did, or nil.
    private func step(_ rootName: String, _ root: XCUIApplication, _ all: [Node]) -> String? {
        let buttons = all.filter { ($0.type == .button || $0.type == .cell || $0.type == .other) && !isForbidden($0) && $0.enabled }
        let switches = all.filter { $0.type == .switch || $0.type == .toggle }
        // A page is identified by its visible texts, so "Turn On All" is tapped once per page.
        let page = all.filter { $0.type == .staticText }.map { $0.label }.prefix(6).joined(separator: "|")
        if !turnedOnAllPages.contains(page),
           let b = buttons.first(where: { matches($0, turnOnAllWords) && !$0.text.contains("turn off") }) {
            turnedOnAllPages.insert(page)
            return tap(rootName, root, b, "turnOnAll")
        }
        if let off = switches.first(where: { $0.value == "0" && !isForbidden($0) }) {
            return tap(rootName, root, off, "switch")
        }
        let allOn = !switches.isEmpty && switches.allSatisfy { $0.value == "1" }
        let confirm = buttons.filter { $0.type == .button && matches($0, confirmWords) && !matches($0, turnOnAllWords) }
        if let ok = confirm.first, allOn || turnedOnAllPages.contains(page) {
            return tap(rootName, root, ok, "confirm")
        }
        if let next = buttons.first(where: { $0.type == .button && matches($0, advanceWords) }) {
            return tap(rootName, root, next, "advance")
        }
        if let ok = confirm.first {
            print("S6 NOTE confirm '\(ok.identifier) \(ok.label)' seen but not tapped: switches=\(switches.count) allOn=\(allOn)")
        }
        return nil
    }

    func testAcceptHealthSheet() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-S6RequestAuth", "YES"]
        app.launch()
        let status = app.staticTexts["authStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "authStatus label not shown")
        sleep(4)   // let requestAuthorization present the sheet or complete
        if status.label == "sharingAuthorized" {
            say("auth_ui", "already_authorized")
            attachScreenshot("already-authorized")
            return
        }
        attachScreenshot("sheet-initial")
        let roots: [(String, XCUIApplication)] = [
            ("carousel", XCUIApplication(bundleIdentifier: "com.apple.Carousel")),
            ("app", app),
        ]
        var where_: Set<String> = []
        var idle = 0
        var crown = 0
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if status.exists && status.label == "sharingAuthorized" { break }
            var did: String?
            for (name, root) in roots {
                guard let all = nodes(name, root) else { continue }
                if all.contains(where: { $0.identifier.contains("Health") || $0.label.contains("Health") }) {
                    where_.insert(name)
                }
                did = step(name, root, all)
                if did != nil { break }
            }
            if let did {
                tapped.append(did)
                print("S6 NOTE tapped \(did)")
                idle = 0
                sleep(2)
                attachScreenshot("after-\(tapped.count)")
                continue
            }
            idle += 1
            // Nothing to tap: scroll with the crown (never swipe down, which can
            // dismiss the sheet like the X). Down a few times, then up.
            if idle % 2 == 0 {
                crown += 1
                let delta: CGFloat = (crown % 8) < 5 ? 1.0 : -1.0
                print("S6 NOTE crown delta=\(delta)")
                XCUIDevice.shared.rotateDigitalCrown(delta: delta)
            }
            if idle % 6 == 0 { attachScreenshot("idle-\(idle)") }
            sleep(2)
        }
        let final = status.exists ? status.label : "label missing"
        say("auth_ui_taps", tapped.isEmpty ? "none" : tapped.joined(separator: ","))
        say("auth_ui_path", tapped.isEmpty ? "none" : Set(tapped.map { $0.components(separatedBy: ":")[0] }).sorted().joined(separator: "+"))
        say("auth_ui_sheet_seen_in", where_.isEmpty ? "none" : where_.sorted().joined(separator: "+"))
        say("auth_ui", final == "sharingAuthorized" ? "accepted" : "not_accepted status=\(final)")
        attachScreenshot("final")
        XCTAssertEqual(final, "sharingAuthorized")
    }
}

final class DoubleTapProbeTest: XCTestCase {
    func testHiddenPrimaryButton() throws {
        let app = XCUIApplication()
        app.launch()
        let button = app.buttons["hiddenPrimary"]
        let exists = button.waitForExistence(timeout: 15)
        say("hidden_button_in_tree", exists ? "yes" : "no")
        if exists { say("hidden_button_hittable", button.isHittable ? "yes" : "no") }
    }
}
