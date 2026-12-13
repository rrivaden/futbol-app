// Feature: multi-platform-watch-apps, Property 15: Heat_Map invariants
//
// For any Match_Record with route items and Periods, the counts of a selection sum to the number
// of route items inside the selected Periods, the whole-Match grid equals the cell-wise sum of the
// per-Period grids, every frame point lies inside the frame, and the frame (size and θ) is the
// same for every selection. Records have 1 to 4 Periods (sometimes touching, sometimes with a
// Break between them) and route points scattered over a randomly rotated 120 × 80 m area around a
// random origin, some outside every Period; every record passes MatchRecordValidator.
// Port of android/core/src/test/kotlin/futbol/core/heat/HeatMapPropertyTest.kt: same seeds,
// iterations and draw order.
// **Validates: Requirements 20.1, 20.3, 20.4**
import Foundation
import XCTest
@testable import FutbolCore

final class HeatMapPropertyTests: XCTestCase {
    private let seedBase = 102_000
    private let iterations = 200
    private let start: Int64 = 1_750_000_000_000

    private func record(_ rng: Prng, _ seed: Int) -> MatchRecord {
        let k = rng.intIn(1, 4)
        var periods: [MatchRecord.Period] = []
        var t = start
        for p in 1...k {
            t += rng.intIn(0, 3) == 0 ? 0 : Int64(rng.intIn(1, 600)) * 1000
            let d = Int64(rng.intIn(60, 2700)) * 1000
            periods.append(MatchRecord.Period(
                period: p, kickoffEpochMs: t, endEpochMs: t + d, durationMs: d, stoppageMs: 0, playingMs: d, sidelineMs: 0
            ))
            t += d
        }
        let end = t + Int64(rng.intIn(0, 300)) * 1000
        let lat0 = Double(rng.intIn(-60_000, 60_000)) / 1000.0
        let lon0 = Double(rng.intIn(-170_000, 170_000)) / 1000.0
        let angle = Double(rng.intIn(0, 359)) * Double.pi / 180
        let n = rng.intIn(0, 9) == 0 ? rng.intIn(0, 3) : rng.intIn(1, 400)
        let times = (0..<n).map { _ in start + Int64(rng.next()) % (end - start + 1) }.sorted()
        let route = times.map { time -> RoutePoint in
            let a = Double(rng.intIn(-6000, 6000)) / 100.0
            let b = Double(rng.intIn(-4000, 4000)) / 100.0
            let dx = a * cos(angle) - b * sin(angle)
            let dy = a * sin(angle) + b * cos(angle)
            return RoutePoint(
                epochMs: time, lat: lat0 + dy / 111_320.0, lon: lon0 + dx / (111_320.0 * cos(lat0 * Double.pi / 180)),
                accuracyM: Double(rng.intIn(0, 50)), speedMps: nil
            )
        }
        return MatchRecord(
            id: "00000000-0000-4000-8000-" + String(format: "%012d", seed),
            app: MatchRecord.App.wear.rawValue,
            appVersion: nil,
            startEpochMs: start,
            endEpochMs: end,
            endReason: "FINISHED",
            settings: MatchRecord.Settings(halfLen: 45, numPeriods: 2, etLen: 15, knockoutAtKickoff: false, scoreOn: false, position: 0),
            periods: periods,
            totals: MatchRecord.Totals(playingMs: periods.reduce(0) { $0 + $1.playingMs }, sidelineMs: 0, elapsedMs: end - start),
            score: nil,
            shootout: nil,
            route: route,
            hr: []
        )
    }

    private func grid(_ m: HeatMapModel, _ where_: String) throws -> HeatMapModel.Grid {
        guard case .grid(let g) = m else { throw PropertyFailure("\(where_): expected a grid, got \(m)") }
        return g
    }

    private func sum(_ counts: [[Int]]) -> Int { counts.reduce(0) { $0 + $1.reduce(0, +) } }

    func testInvariants() throws {
        var grids = 0
        var emptyPeriods = 0
        var outside = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let r = record(rng, seed)
            let where_ = "seed=\(seed) step=check"
            let validation = MatchRecordValidator.validate(MatchRecordCodec.encode(r))
            if validation != .valid { throw PropertyFailure("\(where_): record invalid: \(validation)") }
            // A point on a touching boundary belongs to the earlier Period (the first that holds it).
            let owner: [Int?] = r.route.map { pt in
                r.periods.first { pt.epochMs >= $0.kickoffEpochMs && pt.epochMs <= $0.endEpochMs }?.period
            }
            outside += owner.filter { $0 == nil }.count
            let whole = HeatMap.compute(r, .whole)
            let inMatch = owner.filter { $0 != nil }.count
            if inMatch == 0 {
                if whole != .noRoute { throw PropertyFailure("\(where_): expected noRoute, got \(whole)") }
                continue
            }
            let w = try grid(whole, where_)
            grids += 1
            if sum(w.counts) != inMatch { throw PropertyFailure("\(where_) whole sum \(sum(w.counts)) != \(inMatch)") }
            var acc = [[Int]](repeating: [Int](repeating: 0, count: HeatMap.cols), count: HeatMap.rows)
            for p in r.periods {
                let want = owner.filter { $0 == p.period }.count
                let g = HeatMap.compute(r, .period(p.period))
                let at = "\(where_) period \(p.period)"
                if want == 0 {
                    emptyPeriods += 1
                    if g != .noRoute { throw PropertyFailure("\(at): expected noRoute, got \(g)") }
                    continue
                }
                let pg = try grid(g, at)
                if sum(pg.counts) != want { throw PropertyFailure("\(at) sum \(sum(pg.counts)) != \(want)") }
                let wf = [w.cos, w.sin, w.uMin, w.vMin, w.width, w.height]
                let pf = [pg.cos, pg.sin, pg.uMin, pg.vMin, pg.width, pg.height]
                if wf != pf { throw PropertyFailure("\(at) frame \(pf) != \(wf)") }
                let mx = pg.counts.map { $0.max()! }.max()!
                if pg.max != mx { throw PropertyFailure("\(at) max \(pg.max) != \(mx)") }
                for row in 0..<HeatMap.rows {
                    for col in 0..<HeatMap.cols {
                        acc[row][col] += pg.counts[row][col]
                        if pg.intensity[row][col] != pg.counts[row][col] * 255 / pg.max {
                            throw PropertyFailure("\(at) intensity [\(row)][\(col)] \(pg.intensity[row][col])")
                        }
                    }
                }
            }
            if w.counts != acc { throw PropertyFailure("\(where_) whole != sum of Periods") }
            if !(w.width >= HeatMap.uMinSize && w.height >= HeatMap.vMinSize) {
                throw PropertyFailure("\(where_) frame \(w.width) x \(w.height) below the minimum")
            }
            guard let f = HeatMap.frame(r) else { throw PropertyFailure("\(where_): no frame") }
            if f.points.count != inMatch { throw PropertyFailure("\(where_) frame points \(f.points.count) != \(inMatch)") }
            for p in f.points {
                if !(p.u >= f.uMin && p.u <= f.uMin + f.width) { throw PropertyFailure("\(where_) u \(p.u) outside \(f.uMin)+\(f.width)") }
                if !(p.v >= f.vMin && p.v <= f.vMin + f.height) { throw PropertyFailure("\(where_) v \(p.v) outside \(f.vMin)+\(f.height)") }
            }
            let c = Double(w.cos) / Double(HeatMap.scale)
            let s = Double(w.sin) / Double(HeatMap.scale)
            if !(w.cos >= 0 && abs(c * c + s * s - 1) < 1e-8) { throw PropertyFailure("\(where_) axis \(w.cos), \(w.sin)") }
        }
        if !(grids > iterations / 2 && emptyPeriods > 5 && outside > 100) {
            throw PropertyFailure("coverage grids=\(grids) emptyPeriods=\(emptyPeriods) outside=\(outside)")
        }
    }
}
