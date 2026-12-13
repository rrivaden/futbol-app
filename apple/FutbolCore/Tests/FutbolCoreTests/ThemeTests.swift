// Port of garmin/test/ThemeColoursTest.mc: the palette values, GOOD = ACCENT, zone colours and
// the contrast rule (Rec. 601 luma >= 128 gives BG). The WCAG contrast helpers and the colour
// table of the watch-ui-redesign design "Colour" (4.5:1 for text, 3:1 for glyphs).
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

    // MARK: - Contrast (watch-ui-redesign design "Colour")

    private static let text = 4.5
    private static let glyph = 3.0
    private static let lockedFill = 0x333333

    /// `fg` over black at `alpha` (the Sideline panel fills).
    private func over(_ fg: Int, alpha: Double) -> Int {
        func ch(_ shift: Int) -> Int { Int((Double((fg >> shift) & 0xFF) * alpha).rounded()) }
        return (ch(16) << 16) | (ch(8) << 8) | ch(0)
    }

    private func assertContrast(
        _ fg: Int, _ bg: Int, atLeast min: Double, _ use: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let r = Theme.contrastRatio(fg, bg)
        XCTAssertGreaterThanOrEqual(
            r, min, "\(use): \(String(format: "%06X on %06X is %.2f:1, needs %.1f:1", fg, bg, r, min))",
            file: file, line: line
        )
    }

    func testContrastKnownValues() {
        XCTAssertEqual(Theme.contrastRatio(0x000000, 0xFFFFFF), 21, accuracy: 0.001)
        XCTAssertEqual(Theme.contrastRatio(0xFFFFFF, 0x000000), 21, accuracy: 0.001)
        XCTAssertEqual(Theme.contrastRatio(0x777777, 0xFFFFFF), 4.48, accuracy: 0.01)
        XCTAssertEqual(Theme.contrastRatio(0x123456, 0x123456), 1, accuracy: 0.001)
        XCTAssertEqual(Theme.relativeLuminance(0x000000), 0, accuracy: 1e-9)
        XCTAssertEqual(Theme.relativeLuminance(0xFFFFFF), 1, accuracy: 1e-9)
        XCTAssertEqual(Theme.contrastRatio(Theme.Role.accent.rgb, 0x000000), 6.9, accuracy: 0.05)
        XCTAssertEqual(Theme.contrastRatio(Theme.Role.text.rgb, Theme.Role.accent.rgb), 3.05, accuracy: 0.05)
        XCTAssertEqual(Theme.contrastRatio(Theme.Role.bad.rgb, 0x000000), 2.7, accuracy: 0.05)
        XCTAssertEqual(Theme.badText, 0xFF453A)
    }

    func testTextOnEveryRole() {
        XCTAssertEqual(Theme.textOn(.accent), .bg) // onColor picks white here (3.1:1)
        XCTAssertEqual(Theme.textOn(.stoppage), .bg)
        XCTAssertEqual(Theme.textOn(.home), .bg)
        XCTAssertEqual(Theme.textOn(.away), .bg)
        XCTAssertEqual(Theme.textOn(.bad), .text)
        XCTAssertEqual(Theme.textOn(.bg), .text)
        XCTAssertEqual(Theme.textOn(.text), .bg)
        for role in Theme.Role.allCases {
            let on = Theme.textOn(role)
            let other: Theme.Role = on == .bg ? .text : .bg
            XCTAssertGreaterThanOrEqual(
                Theme.contrastRatio(on.rgb, role.rgb), Theme.contrastRatio(other.rgb, role.rgb), role.vectorName
            )
        }
        XCTAssertEqual(Theme.onColor(.accent), .text, "onColor stays unchanged for its callers")
    }

    /// One assertion per row of the design colour table.
    func testDesignColourTable() {
        let bg = Theme.Role.bg.rgb
        let white = Theme.Role.text.rgb
        let muted = Theme.Role.muted.rgb
        assertContrast(white, bg, atLeast: Self.text, "TEXT on BG (values)")
        assertContrast(muted, bg, atLeast: Self.text, "MUTED on BG (labels)")
        assertContrast(Theme.Role.accent.rgb, bg, atLeast: Self.text, "ACCENT on BG (GPS OK, scored, Resume)")
        assertContrast(Theme.Role.stoppage.rgb, bg, atLeast: Self.text, "STOPPAGE on BG (stoppage, HALF TIME)")
        assertContrast(Theme.Role.home.rgb, bg, atLeast: Self.text, "HOME on BG (scores)")
        assertContrast(Theme.Role.away.rgb, bg, atLeast: Self.text, "AWAY on BG (scores)")
        assertContrast(Theme.badText, bg, atLeast: Self.text, "badText on BG (Stop, missed, destructive)")
        for role in [Theme.Role.accent, .stoppage, .home, .away] {
            assertContrast(bg, role.rgb, atLeast: Self.text, "BG on \(role.vectorName) (Action_Bar, pills, toasts)")
        }
        assertContrast(white, Theme.Role.bad.rgb, atLeast: Self.text, "TEXT on BAD (error toasts)")
        assertContrast(muted, Self.lockedFill, atLeast: Self.text, "MUTED on 0x333333 (locked Action_Bar)")
        assertContrast(white, over(Theme.Role.accent.rgb, alpha: 0.25), atLeast: 12, "TEXT on ACCENT 25 % (Resume)")
        assertContrast(white, over(Theme.Role.bad.rgb, alpha: 0.35), atLeast: 12, "TEXT on BAD 35 % (Stop)")
        assertContrast(Theme.Role.accent.rgb, bg, atLeast: Self.glyph, "ACCENT glyphs on BG")
        assertContrast(Theme.badText, bg, atLeast: Self.glyph, "badText glyphs on BG")
        assertContrast(muted, bg, atLeast: Self.glyph, "MUTED glyphs on BG")
        for role in [Theme.Role.zone1, .zone2, .zone3, .zone4] {
            assertContrast(role.rgb, bg, atLeast: Self.glyph, "\(role.vectorName) heart glyph on BG")
        }
        assertContrast(Theme.badText, bg, atLeast: Self.glyph, "ZONE_5 heart glyph (badText) on BG")
        XCTAssertLessThan(Theme.contrastRatio(Theme.Role.zone5.rgb, bg), Self.glyph, "ZONE_5 itself needs badText")
    }
}
