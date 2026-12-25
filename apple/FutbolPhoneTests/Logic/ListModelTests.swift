// Task 9.2: list and detail read models (phase 9 plan D10, review finding 5). Android
// counterparts: `MatchScreensTest.kt` (list order, score texts, delete) and the
// `scoreText` of `MatchListScreen.kt`.
import FutbolCore
import XCTest
@testable import FutbolPhone

struct FixtureError: Error {
    let name: String
}

@MainActor
final class ListModelTests: XCTestCase {
    private let lines = LogLines()

    private func record(_ name: String) throws -> MatchRecord {
        guard case .ok(let r) = MatchRecordCodec.decode(Fixture.bytes(name)) else {
            throw FixtureError(name: name)
        }
        return r
    }

    private func storeWith(_ names: [String]) throws -> MatchStore {
        let s = MatchStore(io: MemoryStoreIo(), log: lines.logger())
        for n in names {
            let r = try record(n)
            try s.put(r.id, Fixture.bytes(n))
        }
        return s
    }

    func testNewestFirstWithScoreTextsAndImportMarker() throws {
        let s = try storeWith(["valid-regulation", "valid-knockout-et-shootout", "valid-score-off", "valid-imported-fit"])
        let rows = ListModel.rows(s, date: { "d\($0)" })
        // startEpochMs: imported 1743260400000 > score-off 1742050800000 > knockout 1741446000000
        // > regulation 1740841200000.
        XCTAssertEqual(rows.map { String($0.id.suffix(1)) }, ["5", "3", "2", "1"])
        XCTAssertEqual(rows.map(\.scoreText), ["1-1 (5-4 pen)", "Full time", "2-2 (4-3 pen)", "2-1"])
        // Requirement 10.1: score line and Playing Time on one line; imported Matches too.
        XCTAssertEqual(rows.map(\.rowText), [
            "1-1 (5-4 pen) \u{00B7} Play 123:00", "Full time \u{00B7} Play 42:00",
            "2-2 (4-3 pen) \u{00B7} Play 120:00", "2-1 \u{00B7} Play 83:00",
        ])
        XCTAssertEqual(rows.map(\.imported), [true, false, false, false])
        XCTAssertEqual(rows[3].dateText, "d1740841200000")
        XCTAssertEqual(rows[3].accessibilityId, "futbol.row.5e1d0c4a-0000-4000-8000-000000000001")
    }

    /// Cleanup (b): an imported Match shows only the Garmin marker; iOS has no Health state, so
    /// neither model carries any Health text.
    func testImportedMatchShowsOnlyTheGarminMarkerAndNoHealthText() throws {
        let r = try record("valid-imported-fit")
        let row = ListModel.rows([r], date: { "d\($0)" })[0]
        let detail = DetailModel.of(r, date: { "d\($0)" })
        XCTAssertTrue(row.imported)
        XCTAssertTrue(detail.imported)
        XCTAssertEqual(Strings.text("ImportedFromGarmin"), "Imported from Garmin")
        for text in [String(describing: row), String(describing: detail)] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("health"), text)
        }
    }
    func testScoreTextCases() throws {
        let reg = try record("valid-regulation")
        XCTAssertEqual(ListModel.scoreText(reg), "2-1")
        let ko = try record("valid-knockout-et-shootout")
        XCTAssertEqual(ListModel.scoreText(ko), "2-2 (4-3 pen)")
        // Score off with a Shootout: "Pens 4-3".
        var pens = ko
        pens.score = nil
        pens.settings.scoreOn = false
        XCTAssertEqual(ListModel.scoreText(pens), "Pens 4-3")
        // Score off, no Shootout: the Core text "Full time", not a dash.
        let off = try record("valid-score-off")
        XCTAssertNil(off.score)
        XCTAssertEqual(ListModel.scoreText(off), Strings.text("FullTime"))
        XCTAssertEqual(ListModel.scoreText(off), "Full time")
    }

    /// Requirement 10.1: the row text is the score line and the Summary's Play value
    /// (`totals.playingMs` in `Format.mmss`), the same text as Android `rowText`.
    func testRowTextCases() throws {
        let reg = try record("valid-regulation")
        XCTAssertEqual(ListModel.playText(reg), "Play 83:00")
        XCTAssertEqual(ListModel.rowText(reg), "2-1 · Play 83:00")
        let ko = try record("valid-knockout-et-shootout")
        XCTAssertEqual(ListModel.rowText(ko), "2-2 (4-3 pen) · Play 120:00")
        var pens = ko
        pens.score = nil
        pens.settings.scoreOn = false
        XCTAssertEqual(ListModel.rowText(pens), "Pens 4-3 · Play 120:00")
        let off = try record("valid-score-off")
        XCTAssertNil(off.score)
        XCTAssertEqual(ListModel.rowText(off), "Full time · Play 42:00")
        XCTAssertEqual(ListModel.rowText(try record("valid-imported-fit")), "1-1 (5-4 pen) · Play 123:00")
        var short = reg
        short.totals.playingMs = 3_372_999
        XCTAssertEqual(ListModel.playText(short), "Play 56:12")
        short.totals.playingMs = 0
        XCTAssertEqual(ListModel.playText(short), "Play 00:00")
    }

    func testEqualStartsSortById() throws {
        let a = try record("valid-regulation")
        var b = a
        b.id = "5e1d0c4a-0000-4000-8000-0000000000ff"
        XCTAssertEqual(ListModel.rows([b, a], date: { _ in "" }).map(\.id), [a.id, b.id])
    }

    func testDeleteRemovesOnlyThatRecord() throws {
        let s = try storeWith(["valid-regulation", "valid-lost"])
        let reg = try record("valid-regulation")
        let lost = try record("valid-lost")
        XCTAssertTrue(ListModel.delete(reg.id, s))
        XCTAssertEqual(ListModel.rows(s).map(\.id), [lost.id])
        XCTAssertFalse(ListModel.delete(reg.id, s))
        XCTAssertFalse(ListModel.delete("../x", s))
        XCTAssertEqual(s.listIds(), [lost.id])
    }

    func testStoreObserverSeesPutAndDelete() throws {
        let s = MatchStore(io: MemoryStoreIo(), log: lines.logger())
        var calls = 0
        s.observe { calls += 1 }
        let reg = try record("valid-regulation")
        try s.put(reg.id, Fixture.bytes("valid-regulation"))
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(ListModel.delete(reg.id, s))
        XCTAssertFalse(ListModel.delete(reg.id, s)) // nothing removed, no call
        XCTAssertEqual(calls, 2)
    }

    func testEmptyStoreHasNoRows() {
        XCTAssertTrue(ListModel.rows(MatchStore(io: MemoryStoreIo(), log: lines.logger())).isEmpty)
    }

    func testDateTextUsesLocaleAndZone() {
        let t = ListModel.dateText(1_740_841_200_000, locale: Locale(identifier: "en_US_POSIX"), timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertTrue(t.contains("2025"), t)
        XCTAssertTrue(t.contains("15:00") || t.contains("3:00"), t)
    }

    func testDetailUsesFromRecordAndRouteState() throws {
        let reg = try record("valid-regulation")
        let d = DetailModel.of(reg, date: { _ in "x" })
        XCTAssertEqual(d.summary, SummaryModel.fromRecord(reg))
        XCTAssertEqual(d.scoreText, "2-1")
        XCTAssertEqual(d.route.count, 6)
        XCTAssertNil(d.noRouteText)
        var bare = reg
        bare.route = []
        XCTAssertEqual(DetailModel.of(bare).noRouteText, "No route")
        XCTAssertEqual(DetailModel.of(reg, units: .statute).summary, SummaryModel.fromRecord(reg, distUnits: .statute, speedUnits: .statute))
        XCTAssertEqual(DetailModel.units(regionCode: "US"), .statute)
        XCTAssertEqual(DetailModel.units(regionCode: "ES"), .metric)
        XCTAssertEqual(DetailModel.units(regionCode: nil), .metric)
    }
}
