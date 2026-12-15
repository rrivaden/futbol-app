import FutbolCore
import Foundation
/// The Core `Theme` role behind each `PhoneTheme` colour (phase 9 plan D10; parity F27), and the
/// sRGB components (0...1) the SwiftUI colour is built from. Foundation only, so the Linux
/// harness can check the mapping (`PhoneThemeTests`); `UI/PhoneTheme.swift` builds its colours
/// from this table.
enum PhoneThemeRoles {
    static let background: Theme.Role = .bg
    static let text: Theme.Role = .text
    static let muted: Theme.Role = .muted
    static let accent: Theme.Role = .accent
    static let bad: Theme.Role = .bad
    /// Every `PhoneTheme` colour by name, with its role.
    static let all: [(name: String, role: Theme.Role)] = [
        ("background", background), ("text", text), ("muted", muted), ("accent", accent), ("bad", bad),
    ]
    /// sRGB components of `role` (`Theme.Role.rgb` is 0xRRGGBB).
    static func components(_ role: Theme.Role) -> (red: Double, green: Double, blue: Double) {
        let v = role.rgb
        return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
    }
}
