import Foundation
import XCTest
@testable import FutbolCore
/// FitImportMapper from hand-built FitActivity values (task 9.26, port of
/// `android/core/src/test/kotlin/futbol/core/fit/FitImportMapperTest.kt`; design "Garmin FIT import").
final class FitImportMapperTests: XCTestCase {
    private typealias S = FitTestSupport
    private typealias M = FitImportMapper
    private let id = "11111111-2222-4333-8444-555555555555"
    private var t0: Int64 { S.t0 }

    private func regulation(sessionExtra: [FitActivity.DevKey: Int64] = S.dev((5, 2), (6, 1)), totals: Bool = true) -> FitActivity {
        S.activity(
            laps: [
                FitLap(startTime: t0, totalTimerTimeS: 3660.0, dev: S.dev((0, 1), (1, 120), (10, 2700), (11, 60))),
                FitLap(startTime: t0 + 3660, totalTimerTimeS: 2660.0, dev: S.dev((0, 2), (1, 50), (10, 2650), (11, 0))),
            ],
            sessionDev: S.dev((2, 45), (3, 2), (4, 3)) + sessionExtra + (totals ? S.dev((12, 5350), (13, 60)) : [:]),
            records: S.records(t0, t0 + 6300),
            elapsedS: 6320.0
        )
    }

    private func mapped(_ a: FitActivity, _ existing: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws -> MatchRecord {
        guard case .mapped(let r) = M.map(a, existing, newId: { self.id }) else {
            throw NotMapped(result: M.map(a, existing, newId: { self.id }))
        }
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(r)), .valid, "validator", file: file, line: line)
        return r
    }

    private struct NotMapped: Error {
        let result: FitImportMapper.Result
    }

    private func with(_ a: FitActivity, _ change: (inout FitActivity) -> Void) -> FitActivity {
        var b = a
        change(&b)
        return b
    }

    func testRegulationWithScore() throws {
        let r = try mapped(regulation())
        let start = (t0 + 631_065_600) * 1000
        XCTAssertEqual(r.id, id)
        XCTAssertEqual(r.app, "garmin")
        XCTAssertEqual(r.appVersion, "17")
        XCTAssertEqual(r.importRef?.fitActivityId, "1-4024-3456789012-\(t0 - 5)")
        XCTAssertEqual(r.startEpochMs, start)
        XCTAssertEqual(r.endEpochMs, start + 6_320_000)
        XCTAssertNil(r.endReason)
        XCTAssertEqual([r.settings.halfLen, r.settings.numPeriods, r.settings.etLen, r.settings.position], [45, 2, 15, 3])
        XCTAssertTrue(r.settings.scoreOn)
        XCTAssertFalse(r.settings.knockoutAtKickoff)
        XCTAssertEqual(r.score, MatchRecord.TeamScore(home: 2, away: 1))
        XCTAssertNil(r.shootout)
        let p1 = r.periods[0], p2 = r.periods[1]
        XCTAssertEqual(
            [Int64(p1.period), p1.kickoffEpochMs, p1.endEpochMs, p1.durationMs, p1.stoppageMs, p1.playingMs, p1.sidelineMs],
            [1, start, start + 2_760_000, 2_760_000, 120_000, 2_700_000, 60_000]
        )
        XCTAssertEqual(
            [Int64(p2.period), p2.kickoffEpochMs, p2.endEpochMs, p2.durationMs, p2.stoppageMs, p2.playingMs, p2.sidelineMs],
            [2, start + 3_660_000, start + 6_310_000, 2_650_000, 50_000, 2_650_000, 0]
        )
        // Records every 60 s: Period 1 holds records 0..46, Period 2 records 61..105.
        XCTAssertEqual(p1.distanceM, 4600.0)
        XCTAssertEqual(p2.distanceM, 4400.0)
        let hr1 = (0...46).map { 140 + $0 % 20 }
        XCTAssertEqual(p1.avgHr, (hr1.reduce(0, +) + hr1.count / 2) / hr1.count)
        XCTAssertEqual(p1.maxHr, 159)
        XCTAssertEqual(p1.maxSpeedMps, 3.4)
        XCTAssertEqual([r.totals.playingMs, r.totals.sidelineMs, r.totals.elapsedMs], [5_350_000, 60_000, 6_320_000])
        XCTAssertEqual(r.totals.distanceM, 9000.0)
        XCTAssertEqual(r.totals.avgHr, 150)
        XCTAssertEqual(r.totals.maxHr, 182)
        XCTAssertEqual(r.totals.maxSpeedMps, 7.4)
        XCTAssertEqual(r.totals.calories, 812.0)
        XCTAssertEqual(r.route.count, 47 + 45)
        XCTAssertEqual(r.hr.count, 106)
        XCTAssertEqual(r.route[0].lat, 614_000_000.0 * 180 / 2147483648.0)
        XCTAssertEqual(r.route[0].accuracyM, 5.0)
    }

    func testScoreOff() throws {
        let r = try mapped(regulation(sessionExtra: [:]))
        XCTAssertFalse(r.settings.scoreOn)
        XCTAssertNil(r.score)
    }

    func testKnockoutWithEtAndShootout() throws {
        let a = S.activity(
            laps: [
                FitLap(startTime: t0, totalTimerTimeS: 600.0, dev: S.dev((0, 1), (10, 590), (11, 10))),
                FitLap(startTime: t0 + 900, totalTimerTimeS: 600.0, dev: S.dev((0, 2), (10, 600), (11, 0))),
                FitLap(startTime: t0 + 1800, totalTimerTimeS: 300.0, dev: S.dev((0, 3), (10, 300), (11, 0))),
                FitLap(startTime: t0 + 2160, totalTimerTimeS: 300.0, dev: S.dev((0, 4), (10, 300), (11, 0))),
            ],
            sessionDev: S.dev((2, 10), (3, 2), (4, 0), (5, 1), (6, 1), (7, 5), (8, 4), (9, 3), (12, 1790), (13, 10)),
            records: S.records(t0, t0 + 2460),
            elapsedS: 2700.0
        )
        let r = try mapped(a)
        XCTAssertEqual(r.periods.map(\.period), [1, 2, 3, 4])
        XCTAssertEqual(r.settings.etLen, 5)
        XCTAssertTrue(r.settings.knockoutAtKickoff)
        XCTAssertEqual(r.shootout, MatchRecord.ShootoutResult(home: 4, away: 3, kicks: nil))
    }

    func testEtLengthZeroGivesTheDefaultCappedToHalfLength() throws {
        let a = S.activity(
            laps: [
                FitLap(startTime: t0, totalTimerTimeS: 600.0, dev: S.dev((0, 1), (10, 600), (11, 0))),
                FitLap(startTime: t0 + 900, totalTimerTimeS: 600.0, dev: S.dev((0, 2), (10, 600), (11, 0))),
            ],
            sessionDev: S.dev((2, 10), (3, 2), (4, 1), (7, 0), (8, 255), (9, 255)),
            records: S.records(t0, t0 + 1500),
            elapsedS: 1510.0
        )
        let r = try mapped(a)
        XCTAssertEqual(r.settings.etLen, 10)
        XCTAssertTrue(r.settings.knockoutAtKickoff)
        XCTAssertNil(r.shootout, "pens 255 means not played")
        XCTAssertEqual(r.totals.playingMs, 1_200_000, "no fields 12 and 13: sum of the Periods")
        XCTAssertEqual(r.totals.sidelineMs, 0)
        let big = S.activity(laps: a.laps, sessionDev: S.dev((2, 30), (3, 2), (4, 1), (7, 0)), records: a.records, elapsedS: 1510.0)
        XCTAssertEqual(try mapped(big).settings.etLen, 15)
    }

    func testOlderFileWithoutPlayingAndSidelineFields() throws {
        let a = S.activity(
            laps: [
                FitLap(startTime: t0, totalTimerTimeS: 2700.4, dev: S.dev((0, 1))),
                FitLap(startTime: t0 + 3600, totalTimerTimeS: 2700.0, dev: S.dev((0, 2))),
            ],
            sessionDev: S.dev((2, 45), (3, 2), (4, 0)),
            records: S.records(t0, t0 + 6300),
            elapsedS: 6400.0
        )
        let r = try mapped(a)
        XCTAssertEqual(r.periods.map(\.playingMs), [2_700_400, 2_700_000])
        XCTAssertEqual(r.periods.map(\.sidelineMs), [0, 0])
        XCTAssertEqual(r.periods.map(\.durationMs), [2_700_400, 2_700_000])
        XCTAssertEqual(r.periods.map(\.stoppageMs), [0, 0])
        XCTAssertEqual(r.totals.playingMs, 5_400_400)
    }

    func testSemicircles() {
        XCTAssertEqual(M.degrees(1 << 30), 90.0)
        XCTAssertEqual(M.degrees(Int32.min), -180.0)
        XCTAssertEqual(M.degrees(0), 0.0)
        XCTAssertEqual(M.epochMs(1_100_000_000), (1_100_000_000 + 631_065_600) * 1000)
    }

    func testExistingIdReused() throws {
        XCTAssertEqual(try mapped(regulation(), "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee").id, "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
        guard case .mapped(let fresh) = M.map(regulation(), nil) else { return XCTFail("not mapped") }
        XCTAssertEqual(fresh.id.count, 36)
        XCTAssertEqual(MatchRecordValidator.validate(MatchRecordCodec.encode(fresh)), .valid, "generated id passes the id rule")
    }

    func testFailedCases() {
        let ok = regulation()
        XCTAssertEqual(M.map(with(ok) { $0.fileId.type = 1 }, nil), .failed(reason: "file_type"))
        XCTAssertEqual(M.map(with(ok) { $0.fileId.type = nil; $0.developerDataIds = [] }, nil), .failed(reason: "file_type"))
        XCTAssertEqual(M.map(with(ok) { $0.sessions = [] }, nil), .failed(reason: "session"))
        XCTAssertEqual(M.map(with(ok) { $0.fileId.serialNumber = nil }, nil), .failed(reason: "file_id"))
        XCTAssertEqual(M.map(with(ok) { $0.sessions[0].startTime = nil }, nil), .failed(reason: "session.start_time"))
        XCTAssertEqual(M.map(with(ok) { $0.sessions[0].dev = S.dev((3, 2), (4, 0)) }, nil), .failed(reason: "half_length"))
        XCTAssertEqual(M.map(with(ok) { $0.laps = [with2(ok.laps[0]) { $0.dev = S.dev((10, 1)) }] }, nil), .failed(reason: "period"))
        XCTAssertEqual(M.map(with(ok) { $0.laps = [with2(ok.laps[0]) { $0.startTime = nil }] }, nil), .failed(reason: "lap.start_time"))
    }

    func testNotFutbol() {
        let ok = regulation()
        let otherApp = [FitActivity.DevDataId(index: 0, applicationId: "00000000-0000-0000-0000-000000000000", applicationVersion: 1)]
        XCTAssertEqual(M.map(with(ok) { $0.developerDataIds = otherApp }, nil), .notFutbol)
        XCTAssertEqual(M.map(with(ok) { $0.developerDataIds = []; $0.fieldDescriptions = [] }, nil), .notFutbol)
        XCTAssertEqual(M.map(with(ok) { $0.fieldDescriptions = ok.fieldDescriptions.filter { $0.name != "half_length" } }, nil), .notFutbol)
        XCTAssertEqual(M.map(with(ok) { $0.fieldDescriptions = ok.fieldDescriptions.filter { $0.name != "period" } }, nil), .notFutbol)
        // Fields from another developer data index do not count.
        XCTAssertEqual(
            M.map(with(ok) { $0.fieldDescriptions = ok.fieldDescriptions.map { var d = $0; d.devIndex = 1; return d } }, nil), .notFutbol
        )
        // The Futbol check comes before the file_id parts.
        XCTAssertEqual(M.map(with(ok) { $0.developerDataIds = otherApp; $0.fileId.serialNumber = nil }, nil), .notFutbol)
        // Upper-case application id is the same id.
        let upper = [FitActivity.DevDataId(index: 0, applicationId: M.garminAppId.uppercased(), applicationVersion: 17)]
        guard case .mapped = M.map(with(ok) { $0.developerDataIds = upper }, id) else { return XCTFail("upper-case id not mapped") }
    }

    private func with2(_ lap: FitLap, _ change: (inout FitLap) -> Void) -> FitLap {
        var l = lap
        change(&l)
        return l
    }
}
