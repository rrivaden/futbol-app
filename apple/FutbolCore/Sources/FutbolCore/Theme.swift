import Foundation

/// Platform-neutral colour roles (design Parity F27 "Theme colour tokens"), ported from
/// garmin/source/ui/Theme.mc lines 26-52. Each role carries its Garmin palette RGB (0xRRGGBB, no
/// alpha); the watchOS UI maps roles to its own colour type. Presenters return roles.
public enum Theme {
    public enum Role: Int, CaseIterable, Sendable {
        case bg, text, muted, dim
        /// Pitch green: ring fill, highlights, Resume, GOOD.
        case accent
        /// Amber: stoppage and half time only.
        case stoppage
        /// Stop, errors.
        case bad
        /// Sky blue.
        case home
        /// Yellow.
        case away
        case zone1, zone2, zone3, zone4, zone5

        static let rgbs: [Int] = [
            0x000000, 0xFFFFFF, 0xAAAAAA, 0x555555, 0x00AA55, 0xFFAA00, 0xAA0000, 0x55AAFF, 0xFFFF55,
            0xAAAAAA, 0x00AAFF, 0x00AA55, 0xFFAA00, 0xAA0000,
        ]
        static let names = [
            "BG", "TEXT", "MUTED", "DIM", "ACCENT", "STOPPAGE", "BAD", "HOME", "AWAY",
            "ZONE_1", "ZONE_2", "ZONE_3", "ZONE_4", "ZONE_5",
        ]

        public var rgb: Int { Self.rgbs[rawValue] }
        /// The vector name (`BG`, `ZONE_1`, ...).
        public var vectorName: String { Self.names[rawValue] }
    }

    /// Garmin `GOOD = ACCENT`.
    public static let good: Role = .accent

    /// HR zone colours 1..5 (index = zone - 1).
    public static let zones: [Role] = [.zone1, .zone2, .zone3, .zone4, .zone5]

    /// Zone colour for HrZones.zoneFor's result; muted when there is no zone.
    public static func zoneColor(_ zone: Int?) -> Role {
        guard let z = zone, z >= 1, z <= zones.count else { return .muted }
        return zones[z - 1]
    }

    /// Rec. 601 luma (0..255) of `rgb`.
    public static func luma(_ rgb: Int) -> Int {
        (299 * ((rgb >> 16) & 0xFF) + 587 * ((rgb >> 8) & 0xFF) + 114 * (rgb & 0xFF)) / 1000
    }

    /// bg or text, whichever contrasts more with `bg` (Rec. 601 luma >= 128 gives bg).
    public static func onColor(_ bg: Role) -> Role { luma(bg.rgb) >= 128 ? .bg : .text }

    // MARK: - Contrast helpers (watch-ui-redesign design "Colour"; UI only, no presenter or vector use)

    /// The red for text and glyphs on black (BAD 0xAA0000 on black is 2.7:1); BAD stays the fill.
    public static let badText = 0xFF453A
    /// WCAG 2 relative luminance (0...1) of `rgb` (0xRRGGBB, sRGB).
    public static func relativeLuminance(_ rgb: Int) -> Double {
        func linear(_ v: Int) -> Double {
            let c = Double(v & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb >> 16) + 0.7152 * linear(rgb >> 8) + 0.0722 * linear(rgb)
    }
    /// WCAG 2 contrast ratio (1...21) of two colours, in either order.
    public static func contrastRatio(_ a: Int, _ b: Int) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
    /// bg (black) or text (white), whichever has the higher WCAG contrast ratio with `bg`. The
    /// watch UI uses it instead of `onColor`, which picks white on ACCENT (3.1:1).
    public static func textOn(_ bg: Role) -> Role {
        contrastRatio(Role.bg.rgb, bg.rgb) >= contrastRatio(Role.text.rgb, bg.rgb) ? .bg : .text
    }
}
