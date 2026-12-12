import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class FileJournalTests: XCTestCase {
    private func kickoff(_ t: Int64 = 1000) -> JournalEntry {
        JournalEntry(t: t, op: "button", m: MetricsSnapshot(), settings: JournalSettings(halfLen: 45), epochMs: 1_793_000_000_000)
    }

    func testRoundTripAndKickoffHook() {
        let dir = TempDir()
        defer { dir.remove() }
        var kickoffs = 0
        let j = FileJournal(dir: dir.url, log: LogLines().logger(), onKickoff: { kickoffs += 1 })
        XCTAssertEqual(j.readAll(), [])
        let e1 = kickoff()
        let e2 = JournalEntry(t: 2000, op: "goal", args: JournalArgs(home: true), m: MetricsSnapshot(distanceM: 10))
        XCTAssertTrue(j.append(e1))
        XCTAssertTrue(j.append(e2))
        XCTAssertEqual(kickoffs, 1)
        XCTAssertEqual(j.readAll(), [e1, e2])
        j.clear()
        XCTAssertEqual(j.readAll(), [])
    }

    func testATornLastLineIsDroppedAndCut() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let lines = LogLines()
        let j = FileJournal(dir: dir.url, log: lines.logger())
        XCTAssertTrue(j.append(kickoff()))
        let h = try FileHandle(forWritingTo: j.url)
        try h.seekToEnd()
        try h.write(contentsOf: Data("{\"t\":20".utf8))
        try h.close()
        XCTAssertEqual(j.readAll()?.count, 1)
        XCTAssertEqual(lines.with("W/FileJournal").count, 1)
        XCTAssertTrue(j.append(JournalEntry(t: 3000, op: "undoGoal", m: MetricsSnapshot())))
        XCTAssertEqual(j.readAll()?.map(\.op), ["button", "undoGoal"])
    }

    func testACompleteBadLineMakesTheJournalUnreadable() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let lines = LogLines()
        let j = FileJournal(dir: dir.url, log: lines.logger())
        XCTAssertTrue(j.append(kickoff()))
        let h = try FileHandle(forWritingTo: j.url)
        try h.seekToEnd()
        try h.write(contentsOf: Data("not json\n".utf8))
        try h.close()
        XCTAssertNil(j.readAll())
        XCTAssertEqual(lines.with("E/FileJournal").count, 1)
    }

    func testAppendFailsWhenTheDirectoryCannotBeCreated() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let blocker = dir.file("blocker")
        XCTAssertTrue(FileManager.default.createFile(atPath: blocker.path, contents: Data()))
        let lines = LogLines()
        let j = FileJournal(dir: blocker.appendingPathComponent("sub"), log: lines.logger())
        XCTAssertFalse(j.append(kickoff()))
        XCTAssertEqual(lines.with("E/FileJournal").count, 1)
    }
}

@MainActor
final class SampleLogTests: XCTestCase {
    func testRoundTripWithNullValues() {
        let dir = TempDir()
        defer { dir.remove() }
        let t = FakeTime()
        let log = SampleLog(dir: dir.url, log: LogLines().logger(), nowMs: { t.now })
        let p1 = RoutePoint(epochMs: 1_793_000_001_000, lat: 52.37021, lon: 4.89512, accuracyM: 4, speedMps: 3.25)
        let p2 = RoutePoint(epochMs: 1_793_000_002_000, lat: -33.5, lon: -70.25, accuracyM: 4, speedMps: nil)
        log.addRoute(p1)
        log.addHr(HrSample(epochMs: 1_793_000_001_500, bpm: 132))
        log.addRoute(p2)
        XCTAssertEqual(log.route(), [p1, p2], "buffer is read before a flush")
        XCTAssertTrue(log.flush())
        let again = SampleLog(dir: dir.url, log: LogLines().logger(), nowMs: { t.now })
        XCTAssertEqual(again.route(), [p1, p2])
        XCTAssertEqual(again.hr(), [HrSample(epochMs: 1_793_000_001_500, bpm: 132)])
        let size = (try? FileManager.default.attributesOfItem(atPath: log.url.path)[.size] as? NSNumber)??.intValue
        XCTAssertEqual(size, 3 * 36)
    }

    func testFlushesEverySixtySeconds() {
        let dir = TempDir()
        defer { dir.remove() }
        let t = FakeTime()
        let log = SampleLog(dir: dir.url, log: LogLines().logger(), nowMs: { t.now })
        log.addHr(HrSample(epochMs: 1, bpm: 100))
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.url.path))
        t.advance(60_000)
        log.addHr(HrSample(epochMs: 2, bpm: 101))
        XCTAssertTrue(FileManager.default.fileExists(atPath: log.url.path))
        let fresh = SampleLog(dir: dir.url, log: LogLines().logger(), nowMs: { t.now })
        XCTAssertEqual(fresh.hr().count, 2)
    }

    func testAPartialTailIsIgnoredAndCutAndUnknownKindsSkipped() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let t = FakeTime()
        let lines = LogLines()
        let log = SampleLog(dir: dir.url, log: lines.logger(), nowMs: { t.now })
        log.addHr(HrSample(epochMs: 1, bpm: 100))
        log.flush()
        var junk = Data(count: 36)
        junk[0] = 9
        junk.append(Data([1, 2, 3]))
        try FileIO.append(junk, to: log.url)
        XCTAssertEqual(log.hr().count, 1)
        log.addHr(HrSample(epochMs: 2, bpm: 101))
        log.flush()
        XCTAssertEqual(log.hr().map(\.bpm), [100, 101])
        XCTAssertFalse(lines.with("W/SampleLog").isEmpty)
        log.clear()
        XCTAssertEqual(log.hr(), [])
    }
}

@MainActor
final class OutboxTests: XCTestCase {
    private let id1 = MatchIds.string(MatchIds.fromKickoff(1_793_000_000_000))
    private let id2 = MatchIds.string(MatchIds.fromKickoff(1_793_000_100_000))

    func testStateMovesAndTheUnsyncedCount() {
        let dir = TempDir()
        defer { dir.remove() }
        let o = Outbox(dir: dir.url, log: LogLines().logger())
        XCTAssertEqual(o.unsyncedCount(), 0)
        XCTAssertTrue(o.write(id1, Data("{}".utf8), .held))
        XCTAssertEqual(o.state(id1), .held)
        XCTAssertEqual(o.unsyncedCount(), 0, "held is not counted")
        XCTAssertTrue(o.promote(id1))
        XCTAssertEqual(o.state(id1), .pending)
        XCTAssertTrue(o.write(id2, Data("{}".utf8), .pending))
        XCTAssertEqual(o.unsyncedCount(), 2)
        XCTAssertTrue(o.markSent(id1))
        XCTAssertEqual(o.state(id1), .sent)
        XCTAssertEqual(o.unsyncedCount(), 2, "sent is still unsynced")
        XCTAssertTrue(o.markRejected(id2))
        XCTAssertEqual(o.unsyncedCount(), 1, "rejected is not counted")
        XCTAssertEqual(o.toSend(), [id1])
        XCTAssertTrue(o.ack(id1))
        XCTAssertNil(o.state(id1))
        XCTAssertFalse(o.ack(id1))
        XCTAssertTrue(o.ack(id2), "a rejected record can still be acked away")
        XCTAssertTrue(o.isEmpty)
    }

    func testHeldNeverDemotesPendingAndSentIsKept() {
        let dir = TempDir()
        defer { dir.remove() }
        let o = Outbox(dir: dir.url, log: LogLines().logger())
        XCTAssertTrue(o.write(id1, Data("a".utf8), .pending))
        XCTAssertTrue(o.write(id1, Data("b".utf8), .held))
        XCTAssertEqual(o.state(id1), .pending)
        XCTAssertEqual(o.read(id1), Data("b".utf8))
        XCTAssertTrue(o.markSent(id1))
        XCTAssertTrue(o.write(id1, Data("c".utf8), .pending))
        XCTAssertEqual(o.read(id1), Data("b".utf8), "a sent record is not rewritten")
        XCTAssertTrue(o.deleteHeld(id1))
        XCTAssertEqual(o.state(id1), .sent, "discard never deletes a saved record")
    }

    func testDiscardDeletesHeldAndInvalidIdsAreRefused() {
        let dir = TempDir()
        defer { dir.remove() }
        let lines = LogLines()
        let o = Outbox(dir: dir.url, log: lines.logger())
        XCTAssertTrue(o.write(id1, Data("{}".utf8), .held))
        XCTAssertTrue(o.deleteHeld(id1))
        XCTAssertNil(o.state(id1))
        XCTAssertFalse(o.write("../x", Data(), .pending))
        XCTAssertFalse(o.write(id1.uppercased(), Data(), .pending))
        XCTAssertEqual(lines.with("E/Outbox").count, 2)
    }

    func testAMissingStateCountsAsPendingAndCleanUpRemovesLeftovers() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let lines = LogLines()
        let o = Outbox(dir: dir.url, log: lines.logger())
        try Data("{}".utf8).write(to: dir.file(id1 + ".json"))
        try Data("pending".utf8).write(to: dir.file(id2 + ".state"))
        try Data("x".utf8).write(to: dir.file(id2 + ".json.tmp"))
        XCTAssertEqual(o.state(id1), .pending)
        XCTAssertEqual(o.unsyncedCount(), 1)
        XCTAssertEqual(lines.with("W/Outbox").count, 1, "warned once per id")
        o.cleanUp()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.url.path).sorted()
        XCTAssertEqual(names, [id1 + ".json"])
    }
}

final class MatchIdsTests: XCTestCase {
    func testDeterministicVersion8LowerCase() {
        let a = MatchIds.fromKickoff(1_793_000_000_000)
        XCTAssertEqual(a, MatchIds.fromKickoff(1_793_000_000_000))
        XCTAssertNotEqual(a, MatchIds.fromKickoff(1_793_000_000_001))
        let s = MatchIds.string(a)
        XCTAssertTrue(Outbox.isValidId(s))
        let chars = Array(s)
        XCTAssertEqual(chars[14], "8", "version nibble")
        XCTAssertTrue("89ab".contains(chars[19]), "RFC 9562 variant")
        XCTAssertTrue(s.hasSuffix(String(1_793_000_000_000, radix: 16).suffix(8)))
    }
}
