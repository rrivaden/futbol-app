// Task 7.5 (Match_Record) and Property 3: fixtures, validator, builder and the property that a
// record built by the Core passes the validator and round-trips through the codec.
import Foundation
import XCTest
@testable import FutbolCore

private func fixturesDir() throws -> URL { try SharedPaths.sharedDir().appendingPathComponent("fixtures/match-record") }

final class MatchRecordFixtureTests: XCTestCase {
    func testEveryFixture() throws {
        let dir = try fixturesDir()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".json") }.sorted()
        var valid = 0, invalid = 0
        for n in names {
            let data = try Data(contentsOf: dir.appendingPathComponent(n))
            if n.hasPrefix("valid-") {
                valid += 1
                XCTAssertEqual(MatchRecordValidator.validate(data), .valid, n)
                guard case .ok(let r) = MatchRecordCodec.decode(data) else { XCTFail("\(n) does not decode"); continue }
                XCTAssertEqual(MatchRecordCodec.decode(MatchRecordCodec.encode(r)), .ok(r), "\(n) round-trip")
            } else if n.hasPrefix("invalid-") {
                invalid += 1
                guard let tree = try? JSONValue.parse(data), let rule = tree["_expectRule"]?.stringValue else {
                    XCTFail("\(n) has no _expectRule")
                    continue
                }
                XCTAssertEqual(MatchRecordValidator.validate(data), .invalid(rule: rule), n)
                XCTAssertEqual(MatchRecordCodec.decode(data), .rejected(rule: rule), n)
            } else {
                XCTFail("fixture \(n) is neither valid-* nor invalid-*")
            }
        }
        XCTAssertEqual(valid, 6)
        XCTAssertEqual(invalid, 39)
    }
}

final class MatchRecordValidatorTests: XCTestCase {
    private func validRecord() throws -> String {
        try String(contentsOf: fixturesDir().appendingPathComponent("valid-regulation.json"), encoding: .utf8)
    }

    func testSizeAndJson() {
        XCTAssertEqual(MatchRecordValidator.validate(Data(repeating: 0x20, count: MatchRecordValidator.maxBytes + 1)), .invalid(rule: "size"))
        XCTAssertEqual(MatchRecordValidator.validate(Data("{".utf8)), .invalid(rule: "json"))
        XCTAssertEqual(MatchRecordValidator.validate(Data("[]".utf8)), .invalid(rule: "json"))
        XCTAssertEqual(MatchRecordValidator.validate(Data([0x7B, 0xFF, 0x7D])), .invalid(rule: "json"))
    }

    func testUnknownKeysIgnoredAndWrongTypeFailsFieldRule() throws {
        let s = try validRecord()
        let extra = s.replacingOccurrences(of: "\"schema\": 1", with: "\"schema\": 1, \"futureKey\": {\"x\": 1}")
        XCTAssertNotEqual(extra, s)
        XCTAssertEqual(MatchRecordValidator.validate(Data(extra.utf8)), .valid)
        let wrong = s.replacingOccurrences(of: "\"schema\": 1", with: "\"schema\": \"1\"")
        XCTAssertEqual(MatchRecordValidator.validate(Data(wrong.utf8)), .invalid(rule: "schema"))
    }

    func testIntegralDecimalValidatesAndDecodes() throws {
        let s = try validRecord().replacingOccurrences(of: "\"schema\": 1", with: "\"schema\": 1.0")
        XCTAssertEqual(MatchRecordValidator.validate(Data(s.utf8)), .valid)
        guard case .ok(let r) = MatchRecordCodec.decode(Data(s.utf8)) else { return XCTFail("1.0 does not decode") }
        XCTAssertEqual(r.schema, 1)
    }
}

final class MatchRecordBuilderTests: XCTestCase {
    private func finished(_ setup: (ControllerRig) -> Void) -> ControllerRig {
        let r = ControllerRig()
        setup(r)
        return r
    }

    func testRegulation() throws {
        let r = finished { r in
            r.ctl.applyHalfLength(.int(1))
            r.met.hr = 150
            r.met.avgHr = 150
            r.met.maxHr = 170
            r.ctl.onButton()
            r.run(65_000)
            r.ctl.onGoal(true)
            r.ctl.onEndHalfConfirmed()
            r.time.advance(300_000)
            r.ctl.onButton()
            r.run(61_000)
            r.ctl.onEndHalfConfirmed()
        }
        let id = UUID()
        let rec = try XCTUnwrap(MatchRecordBuilder.build(controller: r.ctl, id: id, appVersion: "0.1.0", route: [], hr: []))
        XCTAssertEqual(rec.id, id.uuidString.lowercased())
        XCTAssertEqual(rec.app, "watchos")
        XCTAssertEqual(rec.endReason, "FINISHED")
        XCTAssertEqual(rec.periods.count, 2)
        XCTAssertEqual(rec.score, MatchRecord.TeamScore(home: 1, away: 0))
        XCTAssertNil(rec.shootout)
        XCTAssertEqual(rec.totals.playingMs, rec.periods[0].playingMs + rec.periods[1].playingMs)
        XCTAssertEqual(rec.totals.avgHr, 150)
        XCTAssertEqual(rec.totals.maxHr, 170)
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(rec)), .valid)
    }

    func testKnockoutEtShootoutScoreOffAndLost() throws {
        let r = finished { r in
            r.ctl.applyHalfLength(.int(1))
            r.ctl.applyEtLength(.int(1))
            r.ctl.applyKnockout(.bool(true))
            r.ctl.applyScoreEnabled(.bool(false))
            r.ctl.onButton()
            for _ in 0..<2 {
                r.run(60_000)
                r.ctl.onEndHalfConfirmed()
                if r.ctl.getState() == .halftime { r.ctl.onButton() }
            }
            r.ctl.onExtraTimeChosen()
            r.ctl.onButton()
            r.run(60_000)
            r.ctl.onEndHalfConfirmed()
            r.ctl.onButton()
            r.run(60_000)
            r.ctl.onEndHalfConfirmed()
            r.ctl.onPenaltiesChosen()
            r.ctl.onKick(true, true)
            r.ctl.onKick(false, false)
            r.ctl.onRecorderLost()
        }
        let rec = try XCTUnwrap(MatchRecordBuilder.build(controller: r.ctl, id: UUID(), appVersion: nil, route: [], hr: []))
        XCTAssertEqual(rec.endReason, "LOST")
        XCTAssertNil(rec.score)
        XCTAssertEqual(rec.periods.count, 4)
        XCTAssertEqual(rec.shootout, MatchRecord.ShootoutResult(home: 1, away: 0, kicks: [.init(home: true, scored: true), .init(home: false, scored: false)]))
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(rec)), .valid)
    }

    private func input(_ stats: [PeriodStats], calories: Int? = nil) -> MatchRecordBuilder.Input {
        let k: Int64 = 1_793_000_000_000
        var times: [PeriodTimes] = []
        for (i, s) in stats.enumerated() {
            times.append(PeriodTimes(period: s.period, kickoffNowMs: Int64(i) * 4_000_000, endNowMs: Int64(i) * 4_000_000 + 3_000_000))
        }
        return MatchRecordBuilder.Input(
            id: "00000000-0000-4000-8000-000000000001", app: .watchos, appVersion: nil, endReason: .finished,
            kickoffNowMs: 0, kickoffEpochMs: k, summaryEntryNowMs: Int64(stats.count) * 4_000_000,
            settings: KickoffSettings(halfLen: 45, numPeriods: 2, etLen: 15, knockoutAtKickoff: false, scoreOn: false, position: 0),
            periodTimes: times, periodStats: stats, score: nil, shootoutPlayed: false, shootoutKicks: [], elapsedMs: nil,
            lastMetrics: MetricsSnapshot(calories: calories)
        )
    }

    func testValidityRules() {
        let start: Int64 = 1_793_000_000_000
        let p1 = PeriodStats(period: 1, durationMs: 3_000_000, playingMs: 1_000_000, distanceM: 60_000, avgHr: 160, maxHr: 150, maxSpeedMps: 20)
        let p2 = PeriodStats(period: 2, durationMs: 3_000_000, playingMs: 3_000_000, avgHr: 100, maxHr: 180)
        let inp = input([p1, p2], calories: 12_000)
        let end = start + 8_000_000
        let route = [
            RoutePoint(epochMs: end + 1, lat: 1, lon: 1, accuracyM: 5, speedMps: 3), // after Summary entry: dropped
            RoutePoint(epochMs: start + 10, lat: 1, lon: 1, accuracyM: nil, speedMps: 3), // nil accuracy: dropped
            RoutePoint(epochMs: start + 30, lat: 1, lon: 1, accuracyM: 5, speedMps: 20), // speed 20: nil
            RoutePoint(epochMs: start + 20, lat: 91, lon: 1, accuracyM: 5, speedMps: 1), // lat out of range: dropped
            RoutePoint(epochMs: start + 5, lat: 1, lon: 1, accuracyM: 60, speedMps: 1), // accuracy > 50: dropped
        ]
        let hr = [HrSample(epochMs: start + 50, bpm: 300), HrSample(epochMs: start + 40, bpm: 120), HrSample(epochMs: start - 1, bpm: 120)]
        let rec = MatchRecordBuilder.build(inp, route: route, hr: hr)
        XCTAssertEqual(rec.route, [RoutePoint(epochMs: start + 30, lat: 1, lon: 1, accuracyM: 5, speedMps: nil)])
        XCTAssertEqual(rec.hr, [HrSample(epochMs: start + 40, bpm: 120)])
        XCTAssertNil(rec.periods[0].avgHr) // avgHr > maxHr: both nil
        XCTAssertNil(rec.periods[0].maxHr)
        XCTAssertNil(rec.periods[0].distanceM) // > 50,000
        XCTAssertNil(rec.periods[0].maxSpeedMps) // > 15
        XCTAssertNil(rec.totals.avgHr) // totals HR comes from the last metrics, which have none
        XCTAssertNil(rec.totals.calories) // > 10,000
        XCTAssertEqual(rec.totals.elapsedMs, end - start)
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(rec)), .valid)
    }

    /// The totals stats are the Session values of the last metrics read (what the live Summary
    /// totals page shows), not values derived from the Periods.
    func testTotalsStatsFromLastMetrics() {
        let p1 = PeriodStats(period: 1, durationMs: 3_000_000, playingMs: 1_000_000, distanceM: 1000, avgHr: 100, maxHr: 150, maxSpeedMps: 5)
        let p2 = PeriodStats(period: 2, durationMs: 3_000_000, playingMs: 3_000_000, distanceM: 2000, avgHr: 141, maxHr: 170, maxSpeedMps: 6)
        var inp = input([p1, p2])
        inp.lastMetrics = MetricsSnapshot(distanceM: 3500, avgHr: 128, maxHr: 175, maxSpeedMps: 7.5, calories: 600)
        let t = MatchRecordBuilder.build(inp, route: [], hr: []).totals
        XCTAssertEqual(t.distanceM, 3500)
        XCTAssertEqual(t.avgHr, 128)
        XCTAssertEqual(t.maxHr, 175)
        XCTAssertEqual(t.maxSpeedMps, 7.5)
        XCTAssertEqual(t.calories, 600)
        inp.lastMetrics = MetricsSnapshot(distanceM: 60_000, avgHr: 180, maxHr: 170, maxSpeedMps: 20)
        let bad = MatchRecordBuilder.build(inp, route: [], hr: []).totals
        XCTAssertNil(bad.distanceM)
        XCTAssertNil(bad.avgHr)
        XCTAssertNil(bad.maxHr)
        XCTAssertNil(bad.maxSpeedMps)
    }
}

// Feature: multi-platform-watch-apps, record totals at Save
// For random finished Matches (the Property 3 generator), the totals page of
// SummaryModel.fromRecord(record) equals the totals page of the live SummaryModel.build at the
// moment the record was built; a snapshot value outside the record's range shows as the
// record's nil ("--"). Mirrors clause C8 of the Kotlin MatchRecordPropertyTest.
// **Validates: Requirement 10.2**
final class MatchRecordTotalsPropertyTests: XCTestCase {
    func testRecordTotalsEqualLiveSummaryTotals() throws {
        var inRangeHits = 0
        for seed in UInt32(30_000)..<UInt32(30_100) {
            let (r, rec) = p3Match(seed: seed)
            let m = r.ctl.snapshot()
            let t = rec.totals
            guard case .totals(let lh, let lrows) = SummaryModel.build(r.ctl, r.settings).pages[0],
                  case .totals(let sh, let srows) = SummaryModel.fromRecord(rec).pages[0] else {
                return XCTFail("seed \(seed): page 0 is not the totals page")
            }
            XCTAssertEqual(lh, sh, "seed \(seed) header")
            func within(_ v: Double?, _ lo: Double, _ hi: Double) -> Bool { v.map { $0 >= lo && $0 <= hi } ?? true }
            let hrPair = m.avgHr.map { (20...250).contains($0) } == true && m.maxHr.map { (20...250).contains($0) } == true && m.avgHr! <= m.maxHr!
            let inRange = within(m.distanceM, 0, 50_000) && within(m.maxSpeedMps, 0, 15) &&
                within(m.calories.map(Double.init), 0, 10_000) && (hrPair || (m.avgHr == nil && m.maxHr == nil))
            let want: [SummaryModel.Row] = inRange ? lrows : lrows.map { row in
                var w = row
                switch row.id {
                case .distance: w.value = Labels.distanceText(t.distanceM, .metric)
                case .hr: w.value = Labels.hrText(t.avgHr, t.maxHr)
                case .maxSpeed: w.value = Labels.speedText(t.maxSpeedMps, .metric)
                case .calories: w.value = Format.metric(t.calories, decimals: 0)
                default: break
                }
                return w
            }
            XCTAssertEqual(srows, want, "seed \(seed): record totals \(t) vs live \(m)")
            if inRange { inRangeHits += 1 }
        }
        XCTAssertGreaterThanOrEqual(inRangeHits, 5, "in-range case hit \(inRangeHits) times")
    }
}

// Feature: multi-platform-watch-apps, Property 3: Match_Record round trip
// For random finished Matches (with out-of-range samples and metrics), the built record passes
// the validator and decode(encode(r)) == r. The fixed seeds are written to
// shared/fixtures/match-record/generated/apple-p3-NN.json for the cross-core check.
// **Validates: Requirements 9.1, 9.6**
final class MatchRecordPropertyTests: XCTestCase {
    private let iterations = 100
    private let seedBase: UInt32 = 30_000

    func testProperty3BuiltRecordsAreValidAndRoundTrip() throws {
        var runs = 0
        for i in 0..<UInt32(iterations) {
            let r = p3Record(seed: seedBase + i)
            let data = MatchRecordCodec.encode(r)
            XCTAssertEqual(MatchRecordValidator.validate(data), .valid, "Property 3 failed: seed=\(seedBase + i)")
            XCTAssertEqual(MatchRecordCodec.decode(data), .ok(r), "Property 3 failed: seed=\(seedBase + i) round trip")
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
        // The fixed seeds for the cross-core check (Android reads git-ignored generated/).
        let gen = try fixturesDir().appendingPathComponent("generated")
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: gen, withIntermediateDirectories: true)
        } catch {
            return XCTFail("cannot create \(gen.path): \(error)")
        }
        for n in try fm.contentsOfDirectory(atPath: gen.path) where n.hasPrefix("apple-") && n.hasSuffix(".json") {
            do { try fm.removeItem(at: gen.appendingPathComponent(n)) } catch { XCTFail("cannot delete \(n): \(error)") }
        }
        for (i, rec) in p3Records(seeds: P3_FIXED_SEEDS).enumerated() {
            let url = gen.appendingPathComponent(String(format: "apple-p3-%02d.json", i))
            do { try MatchRecordCodec.encode(rec).write(to: url) } catch { XCTFail("cannot write \(url.path): \(error)") }
        }
    }
}
