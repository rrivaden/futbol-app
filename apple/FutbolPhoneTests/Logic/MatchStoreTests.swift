// Port of android/phone/src/test/kotlin/futbol/phone/store/MatchStoreTest.kt (task 9.1, plan D9),
// without the `.health` cases: iOS keeps no Health state.
import FutbolCore
import XCTest
@testable import FutbolPhone
@MainActor
final class MatchStoreTests: XCTestCase {
    private let regulationId = "5e1d0c4a-0000-4000-8000-000000000001"
    private let lostId = "5e1d0c4a-0000-4000-8000-000000000004"
    private let importedId = "5e1d0c4a-0000-4000-8000-000000000005"
    private let fitId = "1-4315-3400000001-1112194800"
    private let regulation = Fixture.bytes("valid-regulation")
    private let lost = Fixture.bytes("valid-lost")
    private let imported = Fixture.bytes("valid-imported-fit")
    private let lines = LogLines()
    func testPutGetHasListDelete() throws {
        let io = MemoryStoreIo()
        let s = MatchStore(io: io, log: lines.logger())
        XCTAssertFalse(s.has(regulationId))
        try s.put(regulationId, regulation)
        try s.put(lostId, lost)
        XCTAssertTrue(s.has(regulationId))
        XCTAssertEqual(s.getBytes(regulationId), regulation)
        XCTAssertEqual(s.get(regulationId)?.id, regulationId)
        XCTAssertEqual(s.listIds(), [regulationId, lostId].sorted())
        XCTAssertTrue(s.delete(regulationId))
        XCTAssertFalse(s.has(regulationId))
        XCTAssertEqual(Set(io.files.keys), ["\(lostId).json"])
        XCTAssertFalse(s.delete(regulationId))
    }
    func testSecondPutReplacesAndChangesCount() throws {
        let s = MatchStore(io: MemoryStoreIo(), log: lines.logger())
        let before = s.changes
        try s.put(regulationId, regulation)
        try s.put(regulationId, lost) // raw bytes: the store does not validate on put
        XCTAssertEqual(s.getBytes(regulationId), lost)
        XCTAssertEqual(s.changes, before + 2)
    }
    func testBadIdsAreRejectedBeforeAnyPath() {
        let io = MemoryStoreIo()
        let s = MatchStore(io: io, log: lines.logger())
        for bad in ["../x", "5E1D0C4A-0000-4000-8000-000000000001", "", "5e1d0c4a-0000-4000-8000-00000000001", "a/b",
                    "../5e1d0c4a-0000-4000-8000-0000000001"] {
            XCTAssertThrowsError(try s.put(bad, regulation), bad)
            XCTAssertFalse(s.has(bad))
            XCTAssertNil(s.get(bad))
            XCTAssertFalse(s.delete(bad))
        }
        XCTAssertTrue(io.files.isEmpty)
        XCTAssertEqual(io.reads, 0, "a bad id never reaches the file layer")
    }
    func testCorruptOrMismatchedFilesAreSkippedWithTheRuleOnly() {
        let io = MemoryStoreIo()
        io.files["\(regulationId).json"] = regulation
        io.files["\(lostId).json"] = Data("{ not json".utf8)
        io.files["\(importedId).json"] = regulation // id inside differs from the file name
        let s = MatchStore(io: io, log: lines.logger())
        XCTAssertEqual(s.listIds(), [regulationId])
        let warns = lines.with("W/")
        XCTAssertEqual(warns.count, 2, "one per skipped file")
        XCTAssertNil(s.get(lostId))
        XCTAssertTrue(warns.contains { $0.contains("id mismatch") })
        XCTAssertFalse(warns.contains { $0.contains(lostId) || $0.contains("not json") }, "first 8 chars and rule only")
    }
    func testLeftoverTmpFilesAreDeletedOnOpen() {
        let io = MemoryStoreIo()
        io.files["\(regulationId).json"] = regulation
        io.files["\(lostId).json.tmp"] = lost
        _ = MatchStore(io: io, log: lines.logger())
        XCTAssertEqual(Set(io.files.keys), ["\(regulationId).json"])
    }
    func testFindByFitActivityId() throws {
        let s = MatchStore(io: MemoryStoreIo(), log: lines.logger())
        try s.put(regulationId, regulation)
        XCTAssertNil(s.findByFitActivityId(fitId))
        try s.put(importedId, imported)
        XCTAssertEqual(s.findByFitActivityId(fitId), importedId)
        XCTAssertNil(s.findByFitActivityId("other"))
        s.delete(importedId)
        XCTAssertNil(s.findByFitActivityId(fitId))
    }
    func testFailedWriteThrowsAndKeepsTheOldRecord() throws {
        let io = MemoryStoreIo()
        let s = MatchStore(io: io, log: lines.logger())
        try s.put(regulationId, regulation)
        io.failWrites = true
        XCTAssertThrowsError(try s.put(regulationId, lost))
        XCTAssertEqual(s.getBytes(regulationId), regulation)
    }
    func testFileStoreIoWritesAtomicallyAndReplaces() throws {
        let tmp = TempDir()
        defer { tmp.remove() }
        let matches = tmp.file(MatchStore.dirName) // created on the first write
        let s = MatchStore(io: FileStoreIo(dir: matches), log: lines.logger())
        try s.put(regulationId, lost)
        try s.put(regulationId, regulation) // same id again: replaced, not appended
        let names = try FileManager.default.contentsOfDirectory(atPath: matches.path)
        XCTAssertEqual(names, ["\(regulationId).json"], "no .tmp left after a write")
        XCTAssertEqual(try Data(contentsOf: matches.appendingPathComponent("\(regulationId).json")), regulation)
        // A crash between the temp write and the rename leaves a .tmp; the next open removes it.
        try lost.write(to: matches.appendingPathComponent("\(lostId).json.tmp"))
        let reopened = MatchStore(io: FileStoreIo(dir: matches), log: lines.logger())
        XCTAssertFalse(FileManager.default.fileExists(atPath: matches.appendingPathComponent("\(lostId).json.tmp").path))
        XCTAssertEqual(reopened.listIds(), [regulationId])
        XCTAssertTrue(reopened.delete(regulationId))
        XCTAssertEqual(reopened.listIds(), [])
    }
}
