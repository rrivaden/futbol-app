import FutbolCore
import SwiftUI
/// Core `Theme` roles as SwiftUI colours (phase 9 plan D10; Android `PhoneTheme.kt`): dark
/// background, accent for the route line and the tint, muted for secondary text.
extension Theme.Role {
    /// The role's sRGB colour (`Theme.Role.rgb` is 0xRRGGBB).
    var color: Color {
        let v = rgb
        return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

enum PhoneTheme {
    static let background = Theme.Role.bg.color
    static let text = Theme.Role.text.color
    static let muted = Theme.Role.muted.color
    static let accent = Theme.Role.accent.color
    static let bad = Theme.Role.bad.color
}

extension View {
    /// Applies the phone theme: dark scheme and the accent tint.
    func phoneTheme() -> some View {
        preferredColorScheme(.dark).tint(PhoneTheme.accent)
    }
}
