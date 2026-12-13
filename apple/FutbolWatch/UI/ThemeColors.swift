import FutbolCore
import SwiftUI

extension Color {
    /// An sRGB colour from 0xRRGGBB.
    init(rgb v: Int) {
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    /// Red for text and glyphs on black (`Theme.badText`); BAD stays the fill colour.
    static let badText = Color(rgb: Theme.badText)
    /// Fill of the locked or disabled Action_Bar (MUTED on it is 5.4:1).
    static let lockedFill = Color(rgb: UIMetrics.lockedFillRgb)
}

extension Theme.Role {
    /// The role's sRGB colour (Theme.rgb is 0xRRGGBB).
    var color: Color { Color(rgb: rgb) }

    /// Black or white, whichever contrasts more with this role as a fill (`Theme.textOn`).
    var textOnColor: Color { Theme.textOn(self).color }

    /// The colour for text and glyphs of this role on black: BAD and ZONE_5 (2.7:1) use
    /// `badText`; every other role is its own colour.
    var onBlack: Color { self == .bad || self == .zone5 ? .badText : color }
}

extension MenuModel.Item.Id {
    /// `futbol.menu.<id>` accessibility identifier suffix, for example `end_half`.
    var accessibilitySuffix: String { vectorName.lowercased() }
}
