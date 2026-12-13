import Foundation
import XCTest
@testable import FutbolCore

/// Port of android/core/src/test/kotlin/futbol/core/settings/PendingSettingsTest.kt:
/// PendingSettings and SettingsPushMerge (task 9.20; design "Settings editing from the phone").
/// **Validates: Requirements 18.4, 18.5, 18.6, 18.7**
final class PendingSettingsTests: XCTestCase {
    private let log = FakeLogger()

    private func model(_ seed: [String: Stored] = [:]) -> (MemoryStore, SettingsModel) {
        let store = MemoryStore()
        store.data = seed
        let m = SettingsModel(store)
        m.load()
        return (store, m)
    }

    private func applyPush(_ model: SettingsModel, _ values: [String: Stored?], seq: Int64 = 10) throws -> PendingSettings.Applied {
        let ps = PendingSettings(log)
        XCTAssertTrue(ps.onPush(SettingsPush(seq, values)))
        return try XCTUnwrap(ps.apply(model, .preMatch, journalEmpty: true))
    }

    func testHalfLengthLowersEtLengthThroughOrder() throws {
        let (store, m) = model()
        let a = try applyPush(m, ["halfLen": .int(10)])
        XCTAssertEqual(m.halfLength(), 10)
        XCTAssertEqual(m.etLength(), 10)
        XCTAssertEqual(store.data["halfLen"], .int(10))
        XCTAssertEqual(store.data["etLen"], .int(10))
        XCTAssertEqual(store.writeCount, 2)
        XCTAssertEqual(a.ignored, [])
    }

    func testBothRaisedTogetherApplyHalfLengthFirst() throws {
        let (_, m) = model(["halfLen": .int(15), "etLen": .int(15)])
        let a = try applyPush(m, ["etLen": .int(20), "halfLen": .int(20)])
        XCTAssertEqual(m.halfLength(), 20)
        XCTAssertEqual(m.etLength(), 20)
        XCTAssertEqual(a.ignored, [])
    }

    func testInvalidValuesIgnoredPerKey() throws {
        let (_, m) = model()
        let a = try applyPush(m, [
            "halfLen": .text("30"), "etLen": .double(40.5), "position": .int(2), "maxHr": .int(99),
            "knockout": .int(1), "scoreOn": .bool(false),
        ])
        XCTAssertEqual(a.ignored, ["halfLen", "etLen", "maxHr", "knockout"])
        XCTAssertEqual(m.halfLength(), 45)
        XCTAssertEqual(m.position(), 2)
        XCTAssertFalse(m.scoreEnabled())
        XCTAssertNil(m.maxHr())
        XCTAssertTrue(log.lines.contains("W/Settings: push value ignored: halfLen"))
        XCTAssertFalse(log.lines.contains { $0.contains("30") || $0.contains("40.5") })
    }

    func testReportHoldsAllKeysAndAppliedSeq() throws {
        let (_, m) = model()
        let a = try applyPush(m, ["maxHr": .int(185)], seq: 77)
        XCTAssertEqual(a.appliedSeq, 77)
        XCTAssertEqual(a.report, SettingsReport(77, [
            "halfLen": .int(45), "numPeriods": .int(2), "etLen": .int(15), "knockout": .bool(false),
            "clockDown": .bool(true), "position": .int(0), "scoreOn": .bool(true), "maxHr": .int(185),
        ]))
    }

    func testWatchChangedKeyKeepsWatchValue() throws {
        let (store, m) = model(["halfLen": .int(30)])
        let ps = PendingSettings(log)
        ps.onPush(SettingsPush(10, ["halfLen": .int(20), "position": .int(4)]))
        ps.onWatchChange("halfLen")
        let a = try XCTUnwrap(ps.apply(m, .preMatch, journalEmpty: true))
        XCTAssertEqual(m.halfLength(), 30)
        XCTAssertEqual(m.position(), 4)
        XCTAssertEqual(store.writeCount, 1)
        XCTAssertEqual(a.ignored, [])
    }

    func testRefusedDuringMatchAndKeptPending() {
        let (store, m) = model()
        let ps = PendingSettings(log)
        ps.onPush(SettingsPush(10, ["halfLen": .int(20)]))
        for s in MatchState.Id.allCases where s != .preMatch { XCTAssertNil(ps.apply(m, s, journalEmpty: true)) }
        XCTAssertNil(ps.apply(m, .preMatch, journalEmpty: false))
        XCTAssertEqual(store.writeCount, 0)
        XCTAssertNotNil(ps.pending())
        XCTAssertNotNil(ps.apply(m, .preMatch, journalEmpty: true))
        XCTAssertNil(ps.pending())
        XCTAssertEqual(m.halfLength(), 20)
        XCTAssertNil(ps.apply(m, .preMatch, journalEmpty: true))
    }

    func testStalePushIgnored() {
        let ps = PendingSettings(log, appliedSeq: 10)
        XCTAssertFalse(ps.onPush(SettingsPush(10, ["halfLen": .int(20)])))
        XCTAssertFalse(ps.onPush(SettingsPush(9, ["halfLen": .int(20)])))
        XCTAssertNil(ps.pending())
        XCTAssertTrue(ps.onPush(SettingsPush(11, ["halfLen": .int(20)])))
    }

    func testMergeRules() {
        let a = SettingsPush(10, ["halfLen": .int(20), "position": .int(1)])
        let b = SettingsPush(20, ["halfLen": .int(30), "maxHr": nil])
        let want = SettingsPush(20, ["halfLen": .int(30), "position": .int(1), "maxHr": nil])
        XCTAssertEqual(SettingsPushMerge.merge(a, b), want)
        XCTAssertEqual(SettingsPushMerge.merge(b, a), want)
        XCTAssertEqual(SettingsPushMerge.merge(nil, a), a)
        let e = SettingsPushMerge.merge(a, SettingsPushMerge.Edit("halfLen", .int(25), 30))
        XCTAssertEqual(e, SettingsPush(30, ["halfLen": .int(25), "position": .int(1)]))
        XCTAssertEqual(SettingsPushMerge.merge(nil, SettingsPushMerge.Edit("etLen", .int(5), 5)), SettingsPush(5, ["etLen": .int(5)]))
        XCTAssertNil(SettingsPushMerge.afterReport(e, 30))
        XCTAssertNil(SettingsPushMerge.afterReport(e, 31))
        XCTAssertEqual(SettingsPushMerge.afterReport(e, 29), e)
        // An edit to nil keeps the key (Max HR Off), as Kotlin's `key to null`.
        XCTAssertEqual(SettingsPushMerge.merge(nil, SettingsPushMerge.Edit("maxHr", nil, 5)).values, ["maxHr": nil])
        // Two pushes merged on the watch before apply.
        let ps = PendingSettings(log)
        ps.onPush(a)
        ps.onPush(b)
        XCTAssertEqual(ps.pending(), want)
    }
}
