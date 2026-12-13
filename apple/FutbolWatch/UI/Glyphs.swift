import FutbolCore
import SwiftUI

/// An icon: an SF Symbol or the whistle shape (design "Colour": state is never colour alone).
enum Glyph: Equatable {
    case symbol(String)
    case whistle

    /// GPS by quality: `location.fill` (OK), `location` (weak), `location.slash` (none).
    static func gps(_ q: GpsQuality) -> Glyph {
        switch q {
        case .ok: return .symbol("location.fill")
        case .weak: return .symbol("location")
        case .none: return .symbol("location.slash")
        }
    }

    /// `heart.fill`, or `heart.slash` when there is no HR value.
    static func heart(_ hasValue: Bool) -> Glyph { .symbol(hasValue ? "heart.fill" : "heart.slash") }
}

/// A glyph sized with Dynamic Type: SF Symbols follow the font, the whistle a `@ScaledMetric`
/// square of `base` points.
struct GlyphImage: View {
    let glyph: Glyph
    @ScaledMetric private var side: CGFloat

    init(glyph: Glyph, base: CGFloat = 14) {
        self.glyph = glyph
        _side = ScaledMetric(wrappedValue: base, relativeTo: .body)
    }

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name).font(.system(size: side, weight: .semibold))
        case .whistle:
            WhistleShape().frame(width: side, height: side)
        }
    }
}

/// A referee's whistle in a 24 × 24 grid: the round chamber, the mouthpiece and the ring.
struct WhistleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let o = CGPoint(x: rect.midX - 12 * s, y: rect.midY - 12 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.addEllipse(in: CGRect(origin: p(3, 8), size: CGSize(width: 12 * s, height: 12 * s)))
        path.move(to: p(9, 8))
        path.addLine(to: p(21, 8))
        path.addLine(to: p(21, 13))
        path.addLine(to: p(14, 13))
        path.closeSubpath()
        path.addRoundedRect(
            in: CGRect(origin: p(3, 4), size: CGSize(width: 4 * s, height: 3 * s)),
            cornerSize: CGSize(width: s, height: s)
        )
        return path
    }
}

/// HR zone as filled segments (1..5) of a 5-segment bar, so the zone is not colour alone.
struct ZoneBar: View {
    let zone: Int
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < zone ? color : Theme.Role.dim.color)
                    .frame(width: 6, height: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One Shootout Kick: `checkmark` (ACCENT) scored, `xmark` (badText) missed.
struct KickMark: View {
    let scored: Bool
    @ScaledMetric private var size: CGFloat

    /// `base` 11 pt, 9 pt in the narrow Kick-mark rows (design "Shootout").
    init(scored: Bool, base: CGFloat = 11) {
        self.scored = scored
        _size = ScaledMetric(wrappedValue: base, relativeTo: .footnote)
    }

    var body: some View {
        Image(systemName: scored ? "checkmark" : "xmark")
            .font(.system(size: size, weight: .heavy))
            .foregroundStyle(scored ? Theme.Role.accent.color : Color.badText)
    }
}

/// A score in the team colour: a filled capsule with `textOn` digits, or (Always On) a 2 pt
/// outline with digits in the team colour. `large` is the FULL TIME pill (44 pt, Hero small 30).
struct ScorePill: View {
    let text: String
    let role: Theme.Role
    var outline = false
    var large = false

    var body: some View {
        Group {
            if large { Text(text).heroFont(30) } else { Text(text).scoreFont() }
        }
        .foregroundStyle(outline ? role.color : role.textOnColor)
        .padding(.horizontal, 10)
        .frame(minWidth: large ? 64 : 54, minHeight: large ? 44 : 30)
        .background {
            if outline {
                Capsule().strokeBorder(role.color, lineWidth: 2)
            } else {
                Capsule().fill(role.color)
            }
        }
    }
}

/// A labelled value (Break and Summary tiles): Label over Value, or both on one line.
struct StatTile: View {
    let label: String
    let value: String
    var glyph: Glyph?
    var glyphColor: Color = Theme.Role.muted.color
    var inline = false

    var body: some View {
        if inline {
            HStack(spacing: 4) {
                labelView
                Spacer(minLength: 2)
                Text(value).tileValueFont()
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                labelView
                Text(value).tileValueFont()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var labelView: some View {
        HStack(spacing: 3) {
            if let glyph { GlyphImage(glyph: glyph, base: 11).foregroundStyle(glyphColor) }
            Text(label)
        }
        .labelFont()
    }
}

/// A 4 pt capsule track (DIM) with a fill of `fraction` (0...1).
struct ProgressTrack: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(Theme.Role.dim.color)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(color).frame(width: g.size.width * min(max(fraction, 0), 1), height: 4)
                }
            }
            .accessibilityHidden(true)
    }
}
