// Task 10.4, parity F27 (iOS comp.): the companion's colours are the Core `Theme` roles.
// `UI/PhoneTheme.swift` builds every `PhoneTheme` colour, and `Theme.Role.color` (used directly
// by the heat map for `bg` and `dim`), from `PhoneThemeRoles`; this checks that table.
import FutbolCore
import XCTest
@testable import FutbolPhone
final class PhoneThemeTests: XCTestCase {
    func testColoursAreTheCoreThemeRoles() {
        // Each PhoneTheme colour is the matching Core role, by name.
        let expected: [String: Theme.Role] = [
            "background": .bg, "text": .text, "muted": .muted, "accent": .accent, "bad": .bad,
        ]
        XCTAssertEqual(Set(PhoneThemeRoles.all.map(\.name)), Set(expected.keys))
        for (name, role) in PhoneThemeRoles.all {
            XCTAssertEqual(role, expected[name], name)
        }
        // The sRGB the SwiftUI colour is built from is the role's Garmin palette value.
        let palette: [(Theme.Role, Int)] = [
            (PhoneThemeRoles.background, 0x000000), (PhoneThemeRoles.text, 0xFFFFFF),
            (PhoneThemeRoles.muted, 0xAAAAAA), (PhoneThemeRoles.accent, 0x00AA55),
            (PhoneThemeRoles.bad, 0xAA0000),
        ]
        for (role, rgb) in palette {
            XCTAssertEqual(role.rgb, rgb, "\(role)")
        }
        // Components round-trip to the role's 0xRRGGBB for every role (the heat map's bg and dim too).
        for role in Theme.Role.allCases {
            let c = PhoneThemeRoles.components(role)
            for v in [c.red, c.green, c.blue] {
                XCTAssertTrue((0.0...1.0).contains(v), "\(role) component \(v)")
            }
            let back = Int((c.red * 255).rounded()) << 16 | Int((c.green * 255).rounded()) << 8 | Int((c.blue * 255).rounded())
            XCTAssertEqual(back, role.rgb, "\(role)")
        }
    }
}
