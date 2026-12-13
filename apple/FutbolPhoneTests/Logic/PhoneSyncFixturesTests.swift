// Port of android/phone/src/test/kotlin/futbol/phone/sync/MatchIntakeFixturesTest.kt (task 9.1):
// every shared Match_Record fixture through PhoneSync. invalid-* is rejected with its
// `_expectRule` as the reason; valid-* synced records are stored and acked; the import is refused.
import FutbolCore
import XCTest
@testable import FutbolPhone
@MainActor
final class PhoneSyncFixturesTests: XCTestCase {
    private let pathId = "5e1d0c4a-0000-4000-8000-000000000001"
    private struct Run {
        let session: FakePhoneSession
        let store: MatchStore
        let sync: PhoneSync
    }
    private func makeRun() -> Run {
        let lines = LogLines()
        let session = FakePhoneSession()
        let store = MatchStore(io: MemoryStoreIo(), log: lines.logger())
        return Run(session: session, store: store,
                   sync: PhoneSync(session: session, store: store, scheduler: FakeScheduling(), log: lines.logger()))
    }
    private func files(_ prefix: String) throws -> [String] {
        let dir = TestShared.dir().appendingPathComponent("fixtures/match-record")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }
            .sorted()
    }
    private func expectRule(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        guard let r = text.range(of: #""_expectRule"\s*:\s*"([^"]+)""#, options: .regularExpression) else { return nil }
        let m = text[r]
        let parts = m.split(separator: "\"")
        return parts.count >= 3 ? String(parts[parts.count - 1]) : nil
    }
    func testEveryInvalidFixtureIsRejectedWithItsRule() throws {
        let names = try files("invalid-")
        XCTAssertEqual(names.count, 39, "invalid fixtures")
        for name in names {
            let bytes = try TestShared.data("fixtures/match-record/\(name)")
            let rule = try XCTUnwrap(expectRule(bytes), name)
            let r = makeRun()
            r.sync.dispatch(.file(Incoming(id: pathId, bytes: bytes)))
            XCTAssertEqual(r.session.sent, [["reject": pathId, "reason": rule]], name)
            XCTAssertFalse(r.store.has(pathId), name)
        }
    }
    func testEveryValidFixtureIsAckedOrRefusedAsAnImport() throws {
        let names = try files("valid-")
        XCTAssertEqual(names.count, 6, "valid fixtures")
        for name in names {
            let bytes = try TestShared.data("fixtures/match-record/\(name)")
            guard case .ok(let rec) = MatchRecordCodec.decode(bytes) else { return XCTFail(name) }
            let r = makeRun()
            r.sync.dispatch(.file(Incoming(id: rec.id, bytes: bytes)))
            if rec.app == "garmin" {
                XCTAssertEqual(r.session.sent, [["reject": rec.id, "reason": "import not synced"]], name)
                XCTAssertFalse(r.store.has(rec.id), name)
            } else {
                XCTAssertEqual(r.session.sent, [["ack": rec.id]], name)
                XCTAssertEqual(r.store.getBytes(rec.id), bytes, name)
            }
        }
    }
}
