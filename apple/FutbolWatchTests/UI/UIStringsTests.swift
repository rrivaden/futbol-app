import FutbolCore
import XCTest
@testable import FutbolWatch

/// Every Strings_Table id the Watch_App UI looks up directly (watch-ui-redesign design
/// "Validation and edge cases"): a typo would show the id instead of the text.
final class UIStringsTests: XCTestCase {
    static let uiIds = [
        "SumDist", "SumPlay", "AvgLabel", "Sideline", // Break tiles
        "Discard", "EndMatch", "EndShootout", // confirmation buttons
        "Lock", // Action_Bar accessibility value while locked
        "HealthAccessNeeded", // the only toast that takes a tap
    ]

    func testUiIdsAreInTheStringsTable() {
        let ids = Strings.ids()
        for id in Self.uiIds {
            XCTAssertTrue(ids.contains(id), "Strings id \(id) used by the UI is missing")
        }
    }

    @MainActor
    func testPromptIdsAreInTheStringsTable() {
        let ids = Strings.ids()
        for id in ActionBar.promptIds {
            XCTAssertTrue(ids.contains(id), "Action_Bar prompt id \(id) is missing")
        }
    }
}
