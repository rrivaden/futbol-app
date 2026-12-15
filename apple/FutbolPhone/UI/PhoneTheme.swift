import FutbolCore
import SwiftUI
/// Core `Theme` roles as SwiftUI colours (phase 9 plan D10; Android `PhoneTheme.kt`): dark
/// background, accent for the route line and the tint, muted for secondary text.
extension Theme.Role {
    /// The role's sRGB colour (`PhoneThemeRoles.components`).
    var color: Color {
        let c = PhoneThemeRoles.components(self)
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}
/// The colours come from the role table in `Logic/PhoneThemeRoles.swift` (checked on Linux by
/// `PhoneThemeTests.testColoursAreTheCoreThemeRoles`).
enum PhoneTheme {
    static let background = PhoneThemeRoles.background.color
    static let text = PhoneThemeRoles.text.color
    static let muted = PhoneThemeRoles.muted.color
    static let accent = PhoneThemeRoles.accent.color
    static let bad = PhoneThemeRoles.bad.color
}
extension View {
    /// Applies the phone theme: dark scheme and the accent tint.
    func phoneTheme() -> some View {
        preferredColorScheme(.dark).tint(PhoneTheme.accent)
    }
}
