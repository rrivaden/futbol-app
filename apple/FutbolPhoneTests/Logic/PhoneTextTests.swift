// Task 9.2: the phone-only texts (phase 9 plan D10). A text that has a Core `Strings` id must
// come from `Strings.text(id)`, so no PhoneText may repeat a Core text.
import FutbolCore
import XCTest
@testable import FutbolPhone

final class PhoneTextTests: XCTestCase {
    func testNoCoreTextIsRepeated() {
        let core = Set(Strings.ids().map { Strings.text($0) })
        for t in PhoneText.all {
            XCTAssertFalse(t.isEmpty)
            XCTAssertFalse(core.contains(t), "\(t) has a Core Strings id; use Strings.text")
        }
        XCTAssertEqual(Set(PhoneText.all).count, PhoneText.all.count)
    }

    func testCoreIdsTheScreensUse() {
        for id in ["Settings", "NoRoute", "FullTime", "ImportedFromGarmin", "WatchNotConnected"] {
            XCTAssertTrue(Strings.ids().contains(id), id)
        }
    }

    func testTextsSayNothingIsSentOrTouched() {
        XCTAssertTrue(PhoneText.deleteConfirmText.contains("Health is not touched"))
        XCTAssertTrue(PhoneText.privacyText.contains("no internet access"))
    }
}
