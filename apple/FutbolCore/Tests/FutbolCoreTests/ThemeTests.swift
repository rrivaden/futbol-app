// Port of garmin/test/ThemeColoursTest.mc: the palette values, GOOD = ACCENT, zone colours and
// the contrast rule (Rec. 601 luma >= 128 gives BG).
import XCTest
@testable import FutbolCore

final class ThemeTests: XCTestCase {
    func testPalette() {
        XCTAssertEqual(Theme.Role.bg.rgb, 0x000000)
        XCTAssertEqual(Theme.Role.text.rgb, 0xFFFFFF)
        XCTAssertEqual(Theme.Role.accent.rgb, 0x00AA55)
        XCTAssertEqual(Theme.Role.stoppage.rgb, 0xFFAA00)
        XCTAssertEqual(Theme.Role.home.rgb, 0x55AAFF)
        XCTAssertEqual(Theme.Role.away.rgb, 0xFFFF55)
        XCTAssertEqual(Theme.good, .accent)
        XCTAssertEqual(Theme.Role.allCases.count, 14)
        XCTAssertEqual(Theme.Role.zone5.vectorName, "ZONE_5")
    }

    func testZoneColor() {
        XCTAssertEqual(Theme.zoneColor(nil), .muted)
        XCTAssertEqual(Theme.zoneColor(0), .muted)
        XCTAssertEqual(Theme.zoneColor(6), .muted)
        XCTAssertEqual((1...5).map { Theme.zoneColor($0) }, Theme.zones)
    }

    func testOnColor() {
        XCTAssertEqual(Theme.onColor(.away), .bg) // yellow is light
        XCTAssertEqual(Theme.onColor(.stoppage), .bg)
        XCTAssertEqual(Theme.onColor(.bad), .text)
        XCTAssertEqual(Theme.onColor(.bg), .text)
        XCTAssertEqual(Theme.luma(0xFFFFFF), 255)
    }
}
