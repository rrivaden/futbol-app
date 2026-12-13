import Foundation
import FutbolCore
/// Local projection of a route for drawing, north up (phase 9 plan D10; Android
/// `RouteCanvas.kt` `RouteProjection`): an equirectangular projection around the route's
/// centre in metres, scaled to fit a `w` x `h` box with `pad` on each side, aspect kept. The
/// SwiftUI `Canvas` only strokes `points` and the scale bar.
enum RouteProjection {
    static let earthRadiusM = 6_371_008.8
    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }
    struct Projected: Equatable, Sendable {
        /// Canvas points (origin top left, y down), in route order.
        var points: [Point]
        var metresPerPx: Double
    }
    /// The scale bar: `lengthM` metres drawn `px` points long, labelled `text`.
    struct ScaleBar: Equatable, Sendable {
        var lengthM: Double
        var px: Double
        var text: String
    }
    /// Nil for an empty route (the "No route" state) or a box too small for the padding.
    static func project(_ route: [RoutePoint], w: Double, h: Double, pad: Double) -> Projected? {
        guard !route.isEmpty, w > 2 * pad, h > 2 * pad else { return nil }
        let lats = route.map(\.lat)
        let lons = route.map(\.lon)
        let lat0 = (lats.min()! + lats.max()!) / 2
        let lon0 = (lons.min()! + lons.max()!) / 2
        let k = Double.pi / 180 * earthRadiusM
        let cosLat0 = cos(lat0 * Double.pi / 180)
        let xs = route.map { ($0.lon - lon0) * k * cosLat0 }
        let ys = route.map { ($0.lat - lat0) * k }
        let spanX = max(xs.max()! - xs.min()!, 1)
        let spanY = max(ys.max()! - ys.min()!, 1)
        let scale = min((w - 2 * pad) / spanX, (h - 2 * pad) / spanY) // points per metre
        let midX = (xs.max()! + xs.min()!) / 2
        let midY = (ys.max()! + ys.min()!) / 2
        let pts = xs.indices.map { i in Point(x: w / 2 + (xs[i] - midX) * scale, y: h / 2 - (ys[i] - midY) * scale) }
        return Projected(points: pts, metresPerPx: 1 / scale)
    }
    /// Largest 1, 2 or 5 x 10^n metres not above `maxM` (scale bar length); at least 1 m.
    static func niceLength(_ maxM: Double) -> Double {
        if maxM < 1 { return 1 }
        let p = pow(10, floor(log10(maxM)))
        return [5.0, 2.0, 1.0].map { $0 * p }.first { $0 <= maxM } ?? p
    }
    static func lengthText(_ m: Double) -> String {
        m >= 1000 ? "\(Int(m / 1000)) km" : "\(Int(m)) m"
    }
    /// The bar for a canvas `w` points wide: at most a quarter of the width, as on Android.
    static func scaleBar(_ p: Projected, w: Double) -> ScaleBar {
        let len = niceLength(w / 4 * p.metresPerPx)
        return ScaleBar(lengthM: len, px: len / p.metresPerPx, text: lengthText(len))
    }
}
