import FutbolCore
import SwiftUI

extension Theme.Role {
    /// The role's sRGB colour (Theme.rgb is 0xRRGGBB).
    var color: Color {
        let v = rgb
        return Color(
            red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255
        )
    }
}

extension MenuModel.Item.Id {
    /// `futbol.menu.<id>` accessibility identifier suffix, for example `end_half`.
    var accessibilitySuffix: String { vectorName.lowercased() }
}
