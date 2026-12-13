// Port of android/core/src/test/kotlin/futbol/core/present/SummaryModelFromRecordTest.kt
// (task 9.2a, mirrors Kotlin task 6.4a): SummaryModel.fromRecord gives the Summary pages of a
// stored Match_Record. For a Match played on the controller, fromRecord(record built by
// MatchRecordBuilder) equals the live SummaryModel.build at Summary. The fixture texts are the
// literals the Kotlin test asserts, so the two Cores agree on the same records.
import Foundation
import XCTest
@testable import FutbolCore

final class SummaryModelFromRecordTests: XCTestCase {
    private let id = "5e1d0c4a-0000-4000-8000-0000000000bb"

    private func recordOf(_ r: ControllerRig, file: StaticString = #filePath, line: UInt = #line) throws -> MatchRecord {
        XCTAssertEqual(r.ctl.getState(), .summary, file: file, line: line)
        let input = try XCTUnwrap(MatchRecordBuilder.Input.from(r.ctl, id: id, app: .wear, appVersion: "0.1.0"), file: file, line: line)
        return MatchRecordBuilder.build(input, route: [], hr: [])
    }

    private func totals(_ s: SummaryModel) throws -> (SummaryModel.Header, [SummaryModel.Row]) {
        guard case .totals(let h, let rows) = s.pages[0] else { throw PropertyFailure("page 0 is not the totals page") }
        return (h, rows)
    }

    private func periodPage(_ s: SummaryModel, _ i: Int) throws -> SummaryModel.PeriodPage {
        guard case .period(let p) = s.pages[i] else { throw PropertyFailure("page \(i) is not a Period page") }
        return p
    }

    /// Equal pages, except three totals rows: live, Dist, HR and Max read the device snapshot,
    /// while the record's totals are derived from the Periods (MatchRecordBuilder totals). Those
    /// rows must equal the record's own totals rendered with the same Labels.
    private func assertSameAsLive(_ r: ControllerRig, _ units: UnitSystem = .metric, file: StaticString = #filePath, line: UInt = #line) throws {
        let live = SummaryModel.build(r.ctl, r.settings, distUnits: units)
        let record = try recordOf(r, file: file, line: line)
        let stored = SummaryModel.fromRecord(record, distUnits: units)
        XCTAssertEqual(Array(live.pages.dropFirst()), Array(stored.pages.dropFirst()), file: file, line: line)
        let (lh, lrows) = try totals(live)
        let (sh, srows) = try totals(stored)
        XCTAssertEqual(lh, sh, file: file, line: line)
        let derived: Set<SummaryModel.RowId> = [.distance, .hr, .maxSpeed]
        XCTAssertEqual(lrows.filter { !derived.contains($0.id) }, srows.filter { !derived.contains($0.id) }, file: file, line: line)
        let t = record.totals
        XCTAssertEqual(
            [Labels.distanceText(t.distanceM, units), Labels.hrText(t.avgHr, t.maxHr), Labels.speedText(t.maxSpeedMps, units)],
            srows.filter { derived.contains($0.id) }.map(\.value), file: file, line: line
        )
        XCTAssertEqual(lrows.map { "\($0.id):\($0.label)" }, srows.map { "\($0.id):\($0.label)" }, file: file, line: line)
    }

    private func step(_ r: ControllerRig, _ ms: Int64, _ metresPerS: Double) {
        var left = ms
        while left > 0 {
            let s = min(1000, left)
            r.met.distanceM = (r.met.distanceM ?? 0) + metresPerS * Double(s) / 1000
            r.time.advance(s)
            r.ctl.tick()
            left -= s
        }
    }

    func testRegulationMatchEqualsLive() throws {
        let r = ControllerRig(scoreOn: true)
        r.ctl.applyNumPeriods(2)
        r.ctl.applyHalfLength(1)
        r.met.avgHr = 140
        r.met.maxHr = 170
        r.met.maxSpeedMps = 6.5
        r.met.calories = 42
        r.ctl.onButton()
        step(r, 70000, 3.0)
        r.ctl.onGoal(true)
        r.ctl.onEndHalfConfirmed()
        step(r, 30000, 0.0)
        r.ctl.onButton()
        step(r, 60000, 2.0)
        r.ctl.onEndHalfConfirmed()
        try assertSameAsLive(r)
        try assertSameAsLive(r, .statute)
        let s = SummaryModel.fromRecord(try recordOf(r))
        XCTAssertEqual(s.pages.count, 3)
        XCTAssertEqual(try totals(s).0, .scoreboard(home: "1", away: "0"))
    }

    func testKnockoutShootoutEqualsLive() throws {
        let r = ControllerRig(scoreOn: true)
        r.ctl.applyHalfLength(2)
        r.ctl.applyEtLength(1)
        r.ctl.applyKnockout(true)
        r.met.avgHr = 140
        r.met.maxHr = 170
        r.met.calories = 400
        r.ctl.onButton()
        r.ctl.onGoal(true)
        r.run(130000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onButton()
        r.ctl.onGoal(false)
        r.run(60000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onPenaltiesChosen()
        r.ctl.onKick(true, true)
        r.ctl.onEndShootoutConfirmed()
        try assertSameAsLive(r)
        XCTAssertEqual(try totals(SummaryModel.fromRecord(try recordOf(r))).0, .scoreLine(text: "1-1 (1-0 pen)"))
    }

    func testScoreOffStoppedEqualsLive() throws {
        let r = ControllerRig(scoreOn: false)
        r.ctl.applyHalfLength(1)
        r.ctl.onButton()
        step(r, 5000, 1.0)
        r.ctl.onButton()
        r.ctl.onStopTapped()
        try assertSameAsLive(r)
        XCTAssertEqual(try totals(SummaryModel.fromRecord(try recordOf(r))).0, .fullTime(text: "Full time"))
    }

    /// Property: for random two-half Matches (lengths, goals, pace), fromRecord equals build.
    func testRandomMatchesEqualLive() throws {
        let rnd = Prng(64)
        for _ in 0..<25 {
            let r = ControllerRig(scoreOn: rnd.bool())
            r.ctl.applyNumPeriods(2)
            r.ctl.applyHalfLength(1 + rnd.intIn(0, 2))
            r.met.avgHr = 120 + rnd.intIn(0, 39)
            r.met.maxHr = 170 + rnd.intIn(0, 19)
            r.met.calories = rnd.intIn(0, 499)
            r.ctl.onButton()
            for half in 0..<2 {
                if half == 1 {
                    step(r, Int64(rnd.intIn(1000, 19999)), 0.0)
                    r.ctl.onButton()
                }
                step(r, Int64(rnd.intIn(30000, 199_999)), Double(rnd.intIn(0, 4999)) / 1000)
                if r.ctl.scoreEnabled() && rnd.bool() { r.ctl.onGoal(rnd.bool()) }
                r.ctl.onEndHalfConfirmed()
            }
            try assertSameAsLive(r)
        }
    }

    private func fixture(_ name: String) throws -> MatchRecord {
        let url = try SharedPaths.sharedDir().appendingPathComponent("fixtures/match-record/\(name)")
        guard case .ok(let r) = MatchRecordCodec.decode(try Data(contentsOf: url)) else { throw PropertyFailure("\(name) does not decode") }
        return r
    }

    func testFixturesPagesAndHeaders() throws {
        let labels = ["Play", "Sideline", "Elapsed", "Dist", "HR", "Max", "Cal"]
        let cases: [(String, Int, String)] = [
            ("valid-regulation.json", 3, "Scoreboard"),
            ("valid-knockout-et-shootout.json", 5, "ScoreLine"),
            ("valid-pitch-loop.json", 3, "FullTime"),
            ("valid-lost.json", 2, "Scoreboard"),
            ("valid-imported-fit.json", 5, "ScoreLine"),
            ("valid-score-off.json", 3, "FullTime"),
        ]
        for (name, count, header) in cases {
            let s = SummaryModel.fromRecord(try fixture(name))
            XCTAssertEqual(s.pages.count, count, name)
            let (h, rows) = try totals(s)
            XCTAssertEqual(h.variantName, header, name)
            XCTAssertEqual(rows.map(\.label), labels, name)
            XCTAssertEqual(rows.map(\.id), SummaryModel.RowId.allCases, name)
            for i in 1..<s.pages.count {
                XCTAssertEqual(try periodPage(s, i).rows.count, 5, name)
            }
        }
    }

    func testRegulationFixtureTexts() throws {
        let s = SummaryModel.fromRecord(try fixture("valid-regulation.json"))
        let (h, rows) = try totals(s)
        XCTAssertEqual(h, .scoreboard(home: "2", away: "1"))
        XCTAssertEqual(rows[0].value, "83:00")
        XCTAssertEqual(rows[1].value, "12:00")
        XCTAssertEqual(rows[2].value, "110:00")
        XCTAssertEqual(rows[4].value, "156/186")
        XCTAssertEqual(rows[6].value, "1210")
        XCTAssertEqual(try periodPage(s, 1).title, "1st half")
        let p2 = try periodPage(s, 2)
        XCTAssertEqual(p2.title, "2nd half")
        XCTAssertEqual(p2.playBar, 1.0)
    }

    func testScoreOffFixtureNullsRenderDashes() throws {
        let (_, rows) = try totals(SummaryModel.fromRecord(try fixture("valid-score-off.json")))
        XCTAssertEqual(rows[4].value, "--/--")
        XCTAssertEqual(rows[6].value, "--")
        let k = SummaryModel.fromRecord(try fixture("valid-knockout-et-shootout.json"))
        XCTAssertEqual(try totals(k).0, .scoreLine(text: "2-2 (4-3 pen)"))
        XCTAssertEqual(try periodPage(k, 3).title, "1st ET half")
    }
}
