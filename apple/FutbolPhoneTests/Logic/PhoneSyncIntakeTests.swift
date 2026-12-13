// Port of android/phone/src/test/kotlin/futbol/phone/sync/MatchIntakeTest.kt (task 9.1, plan D5,
// D6) through PhoneSync with a fake session and the in-memory store (Requirements 9.3, 9.5). The
// asset, size and sha256 cases have no counterpart: a WCSessionFile carries none of them.
import FutbolCore
import XCTest
@testable import FutbolPhone
@MainActor
final class PhoneSyncIntakeTests: XCTestCase {
    private let id = "5e1d0c4a-0000-4000-8000-000000000001"
    private let regulation = Fixture.bytes("valid-regulation")
    private let events = Events()
    private let lines = LogLines()
    private lazy var io = MemoryStoreIo(events: events)
    private lazy var session = FakePhoneSession(events: events)
    private lazy var store = MatchStore(io: io, log: lines.logger())
    private lazy var sync = PhoneSync(session: session, store: store, scheduler: FakeScheduling(), log: lines.logger())
    private func file(_ bytes: Data?, id: String? = nil) {
        sync.dispatch(.file(Incoming(id: id ?? self.id, bytes: bytes)))
    }
    private func assertRejected(_ reason: String, id: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let rid = id ?? self.id
        XCTAssertEqual(session.sent, [["reject": rid, "reason": reason]], file: file, line: line)
        XCTAssertFalse(store.has(rid), file: file, line: line)
    }
    func testValidRecordIsStoredBeforeTheAck() {
        file(regulation)
        XCTAssertEqual(store.getBytes(id), regulation)
        XCTAssertEqual(events.list, ["write \(id).json", "transfer ack \(id)"])
        XCTAssertEqual(session.sent, [["ack": id]])
    }
    func testDuplicateIsAckedAgainWithNoDecodeAndNoWrite() {
        file(regulation)
        sync.userInfoTransferFinished(["ack": id], error: nil)
        events.list.removeAll()
        let readsBefore = io.reads
        file(Data("not even json".utf8)) // a duplicate is not decoded
        XCTAssertEqual(events.list, ["transfer ack \(id)"])
        XCTAssertEqual(io.reads, readsBefore, "no read, so no decode")
        XCTAssertEqual(store.getBytes(id), regulation)
    }
    func testDuplicateWithAnUnreadableFileIsStillAcked() throws {
        try store.put(id, regulation)
        events.list.removeAll()
        sync.dispatch(.file(Incoming(id: id, bytes: nil, readFailed: true)))
        XCTAssertEqual(events.list, ["transfer ack \(id)"])
    }
    func testStoreWriteFailureGivesNoReply() {
        io.failOn = ".json"
        file(regulation)
        XCTAssertEqual(session.sent, [])
        XCTAssertFalse(store.has(id))
        XCTAssertTrue(lines.with("E/Intake").contains { $0.hasSuffix("StoreIoError") })
        io.failOn = nil
        file(regulation) // the watch re-sends at its next trigger
        XCTAssertEqual(session.sent, [["ack": id]])
    }
    func testOversizeIsRejected() {
        sync.dispatch(.file(Incoming(id: id, bytes: nil, tooLarge: true)))
        assertRejected("too large")
        sync.userInfoTransferFinished(session.sent[0], error: nil) // else the same reject is deduplicated
        session.sent.removeAll()
        file(Data(count: PhoneContract.maxRecordBytes + 1))
        assertRejected("too large")
    }
    func testReadFailureGivesNoReply() {
        sync.dispatch(.file(Incoming(id: id, bytes: nil, readFailed: true)))
        XCTAssertEqual(session.sent, [])
        XCTAssertTrue(io.files.isEmpty)
    }
    func testCodecRejectionSendsTheRuleName() throws {
        let bad = Fixture.bytes("invalid-schema")
        guard case .rejected(let rule) = MatchRecordCodec.decode(bad) else { return XCTFail("fixture decodes") }
        file(bad)
        assertRejected(rule)
    }
    func testReasonIsCutTo200Characters() {
        let r200 = String(repeating: "r", count: 200)
        XCTAssertEqual(MatchIntake.reason(r200), r200)
        XCTAssertEqual(MatchIntake.reason(r200 + "x"), r200)
        XCTAssertEqual(MatchIntake.reason(String(repeating: "é", count: 201)).count, 200, "characters, as the watch counts")
        XCTAssertEqual(Reply.reject(id, reason: r200 + "x").payload, ["reject": id, "reason": r200])
    }
    func testRecordIdDifferentFromMetadataId() {
        let other = "5e1d0c4a-0000-4000-8000-0000000000ff"
        file(regulation, id: other)
        assertRejected("id mismatch", id: other)
    }
    func testImportedGarminRecordIsNotSynced() throws {
        let imported = Fixture.bytes("valid-imported-fit")
        let importedId = "5e1d0c4a-0000-4000-8000-000000000005"
        file(imported, id: importedId)
        assertRejected("import not synced", id: importedId)
    }
    func testImportRefOnANonGarminAppIsNotSynced() throws {
        guard case .ok(var r) = MatchRecordCodec.decode(regulation) else { return XCTFail("fixture") }
        r.importRef = MatchRecord.ImportRef(fitActivityId: "1-2-3-4")
        let bytes = MatchRecordCodec.encode(r)
        XCTAssertNotEqual(r.app, "garmin")
        if case .ok = MatchRecordCodec.decode(bytes) {
            file(bytes)
            assertRejected("import not synced")
        } else {
            // The Core validator already refuses an import on a non-Garmin app: the rule is the reason.
            guard case .rejected(let rule) = MatchRecordCodec.decode(bytes) else { return }
            file(bytes)
            assertRejected(rule)
        }
    }
    func testBadOrMissingIdIsIgnoredWithNoReplyAndNoPath() {
        for bad in ["../../etc", "5E1D0C4A-0000-4000-8000-000000000001", ""] {
            file(regulation, id: bad)
        }
        sync.dispatch(.file(Incoming(id: nil, bytes: regulation)))
        XCTAssertEqual(session.sent, [])
        XCTAssertTrue(io.files.isEmpty)
        XCTAssertEqual(io.reads, 0)
        XCTAssertEqual(lines.with("W/Intake: bad id").count, 4)
    }
    func testNonFileMessagesGoToTheExtensionsOrAreIgnored() {
        var seen: [WCIncoming] = []
        sync.extensions = [{ m in seen.append(m); return true }]
        sync.dispatch(.messageData(Data([1])))
        sync.dispatch(.applicationContext(["settingsReport": Data("{}".utf8)]))
        XCTAssertEqual(seen, [.messageData(Data([1])), .applicationContext(["settingsReport": Data("{}".utf8)])])
        sync.extensions = []
        sync.dispatch(.message(["live": "open"]))
        XCTAssertEqual(session.sent, [])
    }
    func testStartActivatesTheSession() {
        sync.start()
        XCTAssertEqual(session.activations, 1)
    }
}
