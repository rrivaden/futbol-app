import Foundation
import FutbolCore
/// Geometry and colours of the Heat_Map canvas (task 9.30; Android `heatmap/HeatMapCanvas.kt`).
/// The SwiftUI `Canvas` only fills and strokes what this returns, so the Linux tests check the
/// coordinates. Canvas points, origin top left, y down.
enum PitchGeometry {
    struct Rect: Equatable, Sendable {
        var x: Double
        var y: Double
        var w: Double
        var h: Double
    }
    struct Line: Equatable, Sendable {
        var x1: Double
        var y1: Double
        var x2: Double
        var y2: Double
    }
    /// Pitch lines in 105 x 68 m proportions: outline, halfway line, centre circle (9.15 m) and
    /// the two penalty areas (16.5 x 40.32 m), fitted with a 4 % margin and centred.
    struct Pitch: Equatable, Sendable {
        var outline: Rect
        var halfway: Line
        var centreX: Double
        var centreY: Double
        var circleRadius: Double
        var leftBox: Rect
        var rightBox: Rect
    }
    /// One drawn cell: its rectangle and the grid intensity (1...255).
    struct Cell: Equatable, Sendable {
        var rect: Rect
        var intensity: Int
    }
    static let lengthM = 105.0
    static let widthM = 68.0
    static let circleM = 9.15
    static let boxDepthM = 16.5
    static let boxWidthM = 40.32
    /// Width / height of the canvas: the grid frame's proportions, kept within 0.5...3.
    static func aspectRatio(_ grid: HeatMapModel.Grid) -> Double {
        guard grid.height > 0 else { return 3 }
        return min(max(Double(grid.width) / Double(grid.height), 0.5), 3)
    }
    static func pitch(w: Double, h: Double) -> Pitch {
        let margin = 0.04 * min(w, h)
        let k = max(0, min((w - 2 * margin) / lengthM, (h - 2 * margin) / widthM))
        let pw = lengthM * k
        let ph = widthM * k
        let left = (w - pw) / 2
        let top = (h - ph) / 2
        let boxW = boxDepthM * k
        let boxH = boxWidthM * k
        let boxTop = top + (ph - boxH) / 2
        return Pitch(
            outline: Rect(x: left, y: top, w: pw, h: ph),
            halfway: Line(x1: left + pw / 2, y1: top, x2: left + pw / 2, y2: top + ph),
            centreX: left + pw / 2,
            centreY: top + ph / 2,
            circleRadius: circleM * k,
            leftBox: Rect(x: left, y: boxTop, w: boxW, h: boxH),
            rightBox: Rect(x: left + pw - boxW, y: boxTop, w: boxW, h: boxH)
        )
    }
    /// The grid's cells on a `w` x `h` canvas: column 0 at the left, row 0 at the bottom; cells
    /// with count 0 are left out.
    static func cells(_ grid: HeatMapModel.Grid, w: Double, h: Double) -> [Cell] {
        let cw = w / Double(HeatMap.cols)
        let ch = h / Double(HeatMap.rows)
        var out: [Cell] = []
        for row in 0..<min(HeatMap.rows, grid.counts.count) {
            for col in 0..<min(HeatMap.cols, grid.counts[row].count) where grid.counts[row][col] > 0 {
                let top = h - Double(row + 1) * ch
                out.append(Cell(rect: Rect(x: Double(col) * cw, y: top, w: cw, h: ch), intensity: grid.intensity[row][col]))
            }
        }
        return out
    }
}
/// Cell colour for an intensity 1...255 (Android `heatColor`): `zone2` (low) to `zone4` to
/// `zone5` (high), more opaque when hotter (alpha 0.35 to 0.95). Components are 0...1 sRGB.
/// Android's Compose `lerp` mixes in Oklab; this mixes sRGB components, so the middle shades
/// differ slightly while the end points and the alpha ramp are the same.
enum HeatColor {
    struct RGBA: Equatable, Sendable {
        var r: Double
        var g: Double
        var b: Double
        var a: Double
    }
    static func of(_ intensity: Int) -> RGBA {
        let t = Double(min(max(intensity, 0), 255)) / 255
        let (from, to, f) = t < 0.5 ? (Theme.Role.zone2, Theme.Role.zone4, t * 2) : (Theme.Role.zone4, Theme.Role.zone5, t * 2 - 1)
        func comp(_ rgb: Int, _ shift: Int) -> Double { Double((rgb >> shift) & 0xff) / 255 }
        func mix(_ shift: Int) -> Double { comp(from.rgb, shift) + (comp(to.rgb, shift) - comp(from.rgb, shift)) * f }
        return RGBA(r: mix(16), g: mix(8), b: mix(0), a: 0.35 + 0.6 * t)
    }
}
