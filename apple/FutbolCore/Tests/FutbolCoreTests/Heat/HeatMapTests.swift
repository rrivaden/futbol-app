import Foundation
import XCTest
@testable import FutbolCore

/// Hand-computed Heat_Map cases (task 9.24, port of android/core/src/test/kotlin/futbol/core/heat/
/// HeatMapTest.kt): a 4-point rectangle, one point, points outside every Period, an empty Period,
/// the edge clamp and the rounding helpers. The values follow design "Heat map" and plan D3 by hand:
/// rectangle at lat ±0.0003°, lon ±0.0005° around (0, 0): x = R·0.0005·π/180 = 55.597 m → ±5560 cm,
/// y = R·0.0003·π/180 = 33.358 m → ±3336 cm; Sxy = 0 and Sxx > Syy, so θ = 0. Frame u: w0 = 11120,
/// pad = 556, width 12232, uMin = −6116; v: w0 = 6672, pad = 334, height 7340, vMin = −3670.
/// Columns ⌊556·24/12232⌋ = 1 and ⌊11676·24/12232⌋ = 22; rows ⌊334·16/7340⌋ = 0 and ⌊7006·16/7340⌋ = 15.
final class HeatMapTests: XCTestCase {
    /// A record with only the fields HeatMap reads filled in meaningfully.
    static func record(_ periods: [(Int64, Int64)], _ route: [(Int64, Double, Double)]) -> MatchRecord {
        MatchRecord(
            id: "00000000-0000-4000-8000-000000000001",
            app: MatchRecord.App.wear.rawValue,
            appVersion: nil,
            startEpochMs: periods.first!.0,
            endEpochMs: periods.last!.1,
            endReason: nil,
            settings: MatchRecord.Settings(halfLen: 45, numPeriods: 2, etLen: 15, knockoutAtKickoff: false, scoreOn: true, position: 0),
            periods: periods.enumerated().map { i, p in
                MatchRecord.Period(
                    period: i + 1, kickoffEpochMs: p.0, endEpochMs: p.1, durationMs: p.1 - p.0, stoppageMs: 0,
                    playingMs: p.1 - p.0, sidelineMs: 0
                )
            },
            totals: MatchRecord.Totals(playingMs: 0, sidelineMs: 0, elapsedMs: 0),
            score: nil,
            shootout: nil,
            route: route.map { RoutePoint(epochMs: $0.0, lat: $0.1, lon: $0.2, accuracyM: 5.0, speedMps: nil) },
            hr: []
        )
    }

    struct Cell: Equatable {
        var r: Int
        var c: Int
        var v: Int
        init(_ r: Int, _ c: Int, _ v: Int) {
            self.r = r
            self.c = c
            self.v = v
        }
    }

    static func nonZero(_ g: HeatMapModel.Grid) -> [Cell] {
        g.counts.enumerated().flatMap { r, row in row.enumerated().compactMap { c, v in v > 0 ? Cell(r, c, v) : nil } }
    }

    struct NotAGrid: Error {
        var model: HeatMapModel
    }

    /// The Kotlin `assertIs<HeatMapModel.Grid>`: throws (and so fails the test) on `noRoute`.
    func grid(_ m: HeatMapModel) throws -> HeatMapModel.Grid {
        guard case .grid(let g) = m else { throw NotAGrid(model: m) }
        return g
    }

    private let rectangle: [(Int64, Double, Double)] = [
        (1000, 0.0003, -0.0005), (2000, 0.0003, 0.0005),
        (3000, -0.0003, -0.0005), (4000, -0.0003, 0.0005),
    ]

    func testAxisAlignedRectangle() throws {
        let g = try grid(HeatMap.compute(Self.record([(0, 10_000)], rectangle), .whole))
        XCTAssertEqual(g.cos, 1_000_000_000)
        XCTAssertEqual(g.sin, 0)
        XCTAssertEqual([g.uMin, g.vMin, g.width, g.height], [-6116, -3670, 12232, 7340])
        XCTAssertEqual(Self.nonZero(g), [Cell(0, 1, 1), Cell(0, 22, 1), Cell(15, 1, 1), Cell(15, 22, 1)])
        XCTAssertEqual(g.max, 1)
        XCTAssertEqual(g.intensity[0][1], 255)
        XCTAssertEqual(g.intensity[0][0], 0)
        XCTAssertEqual(g.counts.count, 16)
        XCTAssertEqual(g.counts[0].count, 24)
    }

    func testOnePoint() throws {
        let g = try grid(HeatMap.compute(Self.record([(0, 10_000)], [(1000, 51.5, -0.1)]), .whole))
        XCTAssertEqual([g.cos, g.sin], [1_000_000_000, 0])
        XCTAssertEqual([g.uMin, g.vMin, g.width, g.height], [-1000, -650, 2000, 1300])
        XCTAssertEqual(Self.nonZero(g), [Cell(8, 12, 1)])
    }

    func testPointsOutsideEveryPeriod() {
        // Before kickoff, in the Break, after the end.
        let r = Self.record([(1000, 2000), (5000, 6000)], [(500, 1.0, 1.0), (3000, 1.0, 1.0), (7000, 1.0, 1.0)])
        XCTAssertEqual(HeatMap.compute(r, .whole), .noRoute)
        XCTAssertEqual(HeatMap.compute(r, .period(1)), .noRoute)
        XCTAssertEqual(HeatMap.compute(Self.record([(0, 1)], []), .whole), .noRoute)
    }

    func testEmptyPeriodWhileWholeHasPoints() throws {
        let r = Self.record([(0, 10_000), (20_000, 30_000)], rectangle)
        XCTAssertEqual(HeatMap.compute(r, .period(2)), .noRoute)
        XCTAssertEqual(HeatMap.compute(r, .period(3)), .noRoute)
        let whole = try grid(HeatMap.compute(r, .whole))
        XCTAssertEqual(HeatMap.compute(r, .period(1)), .grid(whole))
    }

    func testPeriodBoundsAreInclusive() throws {
        let r = Self.record([(1000, 4000)], rectangle)
        XCTAssertEqual(Self.nonZero(try grid(HeatMap.compute(r, .whole))).count, 4)
    }

    func testEdgeClamp() {
        // A point on the frame's upper edge (u = uMin + width) would be column 24: clamped to 23.
        XCTAssertEqual(HeatMap.cell(12232, 12232, 24), 23)
        XCTAssertEqual(HeatMap.cell(7340, 7340, 16), 15)
        XCTAssertEqual(HeatMap.cell(0, 7340, 16), 0)
        XCTAssertEqual(HeatMap.cell(-1, 7340, 16), 0)
        XCTAssertEqual(HeatMap.cell(11676, 12232, 24), 22)
    }

    func testRounding() {
        XCTAssertEqual(HeatMath.roundHalfAway(2.5), 3)
        XCTAssertEqual(HeatMath.roundHalfAway(-2.5), -3)
        XCTAssertEqual(HeatMath.roundHalfAway(2.4999), 2)
        XCTAssertEqual(HeatMath.roundDiv(15, 10), 2)
        XCTAssertEqual(HeatMath.roundDiv(-15, 10), -1)
        XCTAssertEqual(HeatMath.roundDiv(-16, 10), -2)
        XCTAssertEqual(HeatMath.floorDiv(-3, 2), -2)
    }
}
