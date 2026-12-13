// Task 9.30: Heat_Map selector options and the per-selection cache. Port of the logic checks of
// android/phone/src/test/kotlin/futbol/phone/heatmap/HeatMapSectionTest.kt (options for 2 and 4
// Periods, a Period with no points, an empty route, one computation per selection, the imported
// record) without the Compose parts.
import FutbolCore
import XCTest
@testable import FutbolPhone
@MainActor
final class HeatMapCacheTests: XCTestCase {
    func testOptionsForTwoAndFourPeriods() throws {
        XCTAssertEqual(
            HeatMapOptions.of(try TestShared.record("valid-regulation.json")).map(\.label),
            ["Whole match", "1st half", "2nd half"]
        )
        let ko = HeatMapOptions.of(try TestShared.record("valid-knockout-et-shootout.json"))
        XCTAssertEqual(ko.map(\.label), ["Whole match", "1st half", "2nd half", "1st ET half", "2nd ET half"])
        XCTAssertEqual(ko.map(\.key), [0, 1, 2, 3, 4])
        XCTAssertEqual(ko[0].selection, .whole)
        XCTAssertEqual(ko[3].selection, .period(3))
    }
    func testUnknownSelectionFallsBackToWholeMatch() throws {
        let opts = HeatMapOptions.of(try TestShared.record("valid-regulation.json"))
        XCTAssertEqual(HeatMapOptions.valid(2, in: opts), 2)
        XCTAssertEqual(HeatMapOptions.valid(4, in: opts), 0)
    }
    func testWholeMatchGivesGrid() async throws {
        let rec = try TestShared.record("valid-pitch-loop.json")
        let cache = HeatMapCache()
        // The whole Match and the 2nd half (the Period of the UI screenshot) both have points.
        for s in [HeatMap.Selection.whole, .period(2)] {
            let m = await cache.get(rec, s)
            guard case .grid = m else { return XCTFail("expected a grid for \(s), got \(m)") }
        }
    }
    func testPeriodWithoutPointsGivesNoRoute() async throws {
        var reg = try TestShared.record("valid-regulation.json")
        let p1 = try XCTUnwrap(reg.periods.first { $0.period == 1 })
        reg.route = reg.route.filter { (p1.kickoffEpochMs...p1.endEpochMs).contains($0.epochMs) }
        XCTAssertFalse(reg.route.isEmpty)
        let cache = HeatMapCache()
        let first = await cache.get(reg, .period(1))
        guard case .grid = first else { return XCTFail("expected a grid, got \(first)") }
        let second = await cache.get(reg, .period(2))
        XCTAssertEqual(second, .noRoute)
    }
    func testEmptyRouteGivesNoRoute() async throws {
        var reg = try TestShared.record("valid-regulation.json")
        reg.route = []
        let m = await HeatMapCache().get(reg, .whole)
        XCTAssertEqual(m, .noRoute)
    }
    func testComputedOncePerSelection() async throws {
        let rec = try TestShared.record("valid-pitch-loop.json")
        let cache = HeatMapCache()
        XCTAssertNil(cache.peek(rec, .whole))
        let a = await cache.get(rec, .whole)
        XCTAssertEqual(cache.computed, 1)
        XCTAssertEqual(cache.peek(rec, .whole), a)
        _ = await cache.get(rec, .period(1))
        XCTAssertEqual(cache.computed, 2)
        _ = await cache.get(rec, .whole)
        _ = await cache.get(rec, .period(1))
        _ = await cache.get(rec, .whole)
        XCTAssertEqual(cache.computed, 2)
        // Same id, other data (a re-import): computed again.
        var changed = rec
        changed.route = Array(rec.route.prefix(rec.route.count / 2))
        _ = await cache.get(changed, .whole)
        XCTAssertEqual(cache.computed, 3)
    }
    func testConcurrentRequestsShareOneComputation() async throws {
        let rec = try TestShared.record("valid-pitch-loop.json")
        let cache = HeatMapCache()
        async let a = cache.get(rec, .whole)
        async let b = cache.get(rec, .whole)
        let (x, y) = await (a, b)
        XCTAssertEqual(x, y)
        XCTAssertEqual(cache.computed, 1)
    }
    func testLeastRecentlyUsedIsEvicted() async throws {
        let rec = try TestShared.record("valid-knockout-et-shootout.json")
        let cache = HeatMapCache(capacity: 2)
        _ = await cache.get(rec, .whole)
        _ = await cache.get(rec, .period(1))
        _ = cache.peek(rec, .whole) // whole is now the most recent
        _ = await cache.get(rec, .period(2))
        XCTAssertNotNil(cache.peek(rec, .whole))
        XCTAssertNil(cache.peek(rec, .period(1)))
    }
    func testImportedRecordGivesModelWithoutError() async throws {
        let imp = try TestShared.record("valid-imported-fit.json")
        let opts = HeatMapOptions.of(imp)
        XCTAssertEqual(opts.count, 5, "whole match and 4 Periods")
        let cache = HeatMapCache()
        for o in opts {
            let m = await cache.get(imp, o.selection)
            switch m {
            case .grid, .noRoute: break
            }
        }
        XCTAssertEqual(cache.computed, opts.count)
    }
}
