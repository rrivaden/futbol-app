import Foundation

/// Heat_Map of a Match_Record (design "Heat map" steps 1 to 5; Requirements 20.1, 20.3 to 20.6).
/// Port of android/core/src/main/kotlin/futbol/core/heat/HeatMap.kt, with the same operation
/// order so both cores give the same grid. Computed on the phone only. After one projection step
/// the algorithm is integer-based. Numerics (plan D3, design question Q2):
///
/// - Frame points are route items with `kickoffEpochMs ≤ t ≤ endEpochMs` of a Period; the origin,
///   θ and the frame come from all of them, whatever the selection.
/// - Projection: `x = R·(lon − lon0)·cos(lat0·π/180)·π/180`, `y = R·(lat − lat0)·π/180` (m), times
///   100 and rounded half away from zero to cm. Means and sums are Doubles in route order.
/// - θ = atan2(2·Sxy, Sxx − Syy)/2, θ ≤ −π/2 gets +π; θ = 0 with fewer than 2 distinct (x, y).
///   `c`, `s` = cos θ, sin θ times 10⁹ rounded half away from zero;
///   `u = roundDiv(x·c + y·s, 10⁹)`, `v = roundDiv(−x·s + y·c, 10⁹)`.
/// - Frame per axis: `pad = roundDiv(w0·5, 100)`, `W = max(w0 + 2·pad, min)` (2000 cm for u,
///   1300 cm for v), `frameMin = floorDiv(min + max − W, 2)`. The axes are never swapped.
/// - Cell: `col = floorDiv((u − uMin)·24, W)`, `row = floorDiv((v − vMin)·16, H)`, clamped.
///
/// libm: Kotlin calls `StrictMath` (fdlibm) for cos, atan2 and sin; here they come from Glibc
/// (Linux) or Darwin libm. Both are correctly rounded or within one ulp for these arguments; a
/// last-bit difference can only change a result at an exact rounding boundary of the 10⁹ scale
/// or of the cm projection, which the vectors would report (never re-recorded, see the vectors
/// README).
///
/// Int64 bounds: projected cm stay below about 10⁸ for any route on Earth (|x|, |y| ≤ π·R·100),
/// and |c|, |s| ≤ 10⁹, so `x·c + y·s` is below 2·10¹⁷ < 2⁶³. Swift's checked arithmetic traps
/// rather than wraps if that ever failed.
public enum HeatMap {
    public static let cols = 24
    public static let rows = 16
    public static let uMinSize: Int64 = 2000
    public static let vMinSize: Int64 = 1300
    public static let rM = 6_371_008.8
    public static let scale: Int64 = 1_000_000_000

    public enum Selection: Equatable, Sendable {
        case whole
        case period(Int)
    }

    /// A frame point in rotated cm coordinates, with the Period number it lies in.
    struct Point: Equatable {
        var u: Int64
        var v: Int64
        var period: Int
    }

    /// θ, frame and the projected frame points of a record.
    struct Frame: Equatable {
        var cos: Int64
        var sin: Int64
        var uMin: Int64
        var vMin: Int64
        var width: Int64
        var height: Int64
        var points: [Point]
    }

    public static func compute(_ record: MatchRecord, _ selection: Selection) -> HeatMapModel {
        guard let f = frame(record) else { return .noRoute }
        let chosen: [Point]
        switch selection {
        case .whole: chosen = f.points
        case .period(let n): chosen = f.points.filter { $0.period == n }
        }
        if chosen.isEmpty { return .noRoute }
        var counts = [[Int]](repeating: [Int](repeating: 0, count: cols), count: rows)
        for p in chosen {
            counts[cell(p.v - f.vMin, f.height, rows)][cell(p.u - f.uMin, f.width, cols)] += 1
        }
        let max = counts.map { $0.max()! }.max()!
        return .grid(HeatMapModel.Grid(
            cos: f.cos, sin: f.sin, uMin: f.uMin, vMin: f.vMin, width: f.width, height: f.height,
            counts: counts,
            max: max,
            intensity: counts.map { row in row.map { $0 * 255 / max } }
        ))
    }

    /// `floorDiv(d·n, size)` clamped to 0..n−1.
    static func cell(_ d: Int64, _ size: Int64, _ n: Int) -> Int {
        Int(Swift.min(Swift.max(HeatMath.floorDiv(d * Int64(n), size), 0), Int64(n) - 1))
    }

    static func frame(_ record: MatchRecord) -> Frame? {
        var raw: [(lat: Double, lon: Double, period: Int)] = []
        for rp in record.route {
            guard let p = record.periods.first(where: { rp.epochMs >= $0.kickoffEpochMs && rp.epochMs <= $0.endEpochMs }) else { continue }
            raw.append((rp.lat, rp.lon, p.period))
        }
        if raw.isEmpty { return nil }
        let n = raw.count
        var sumLat = 0.0
        var sumLon = 0.0
        for r in raw {
            sumLat += r.lat
            sumLon += r.lon
        }
        let lat0 = sumLat / Double(n)
        let lon0 = sumLon / Double(n)
        let cosLat0 = cos(lat0 * Double.pi / 180)
        var xs = [Int64](repeating: 0, count: n)
        var ys = [Int64](repeating: 0, count: n)
        for (i, r) in raw.enumerated() {
            let x = rM * (r.lon - lon0) * cosLat0 * Double.pi / 180
            let y = rM * (r.lat - lat0) * Double.pi / 180
            xs[i] = HeatMath.roundHalfAway(x * 100)
            ys[i] = HeatMath.roundHalfAway(y * 100)
        }
        let (c, s) = axis(xs, ys)
        let us = (0..<n).map { HeatMath.roundDiv(xs[$0] * c + ys[$0] * s, scale) }
        let vs = (0..<n).map { HeatMath.roundDiv(-xs[$0] * s + ys[$0] * c, scale) }
        let (uMin, width) = side(us, uMinSize)
        let (vMin, height) = side(vs, vMinSize)
        return Frame(
            cos: c, sin: s, uMin: uMin, vMin: vMin, width: width, height: height,
            points: (0..<n).map { Point(u: us[$0], v: vs[$0], period: raw[$0].period) }
        )
    }

    /// Fixed-point (cos θ, sin θ) of the main axis.
    private static func axis(_ xs: [Int64], _ ys: [Int64]) -> (Int64, Int64) {
        let n = xs.count
        let distinct = (0..<n).contains { xs[$0] != xs[0] || ys[$0] != ys[0] }
        if !distinct { return (scale, 0) }
        var sx = 0.0
        var sy = 0.0
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for i in 0..<n {
            let x = Double(xs[i])
            let y = Double(ys[i])
            sx += x
            sy += y
            sxx += x * x
            syy += y * y
            sxy += x * y
        }
        let dn = Double(n)
        let cxx = sxx - sx * sx / dn
        let cyy = syy - sy * sy / dn
        let cxy = sxy - sx * sy / dn
        var theta = atan2(2 * cxy, cxx - cyy) / 2
        if theta <= -Double.pi / 2 { theta += Double.pi }
        return (HeatMath.roundHalfAway(cos(theta) * 1e9), HeatMath.roundHalfAway(sin(theta) * 1e9))
    }

    /// (frameMin, size) of one axis.
    private static func side(_ a: [Int64], _ minSize: Int64) -> (Int64, Int64) {
        let lo = a.min()!
        let hi = a.max()!
        let w0 = hi - lo
        let pad = HeatMath.roundDiv(w0 * 5, 100)
        let w = Swift.max(w0 + 2 * pad, minSize)
        return (HeatMath.floorDiv(lo + hi - w, 2), w)
    }
}
