// Task 9.1, plan D4: the received file is read inside the callback, bounded at maxRecordBytes + 1,
// with the size from the file attributes first.
import XCTest
@testable import FutbolPhone
final class IncomingReadTests: XCTestCase {
    private let id = "5e1d0c4a-0000-4000-8000-000000000001"
    func testReadsTheWholeFileUnderTheLimit() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let url = dir.file("f.json")
        try Data("{\"a\":1}".utf8).write(to: url)
        XCTAssertEqual(Incoming.read(url, id: id), Incoming(id: id, bytes: Data("{\"a\":1}".utf8)))
        XCTAssertEqual(Incoming.read(url, id: id, limit: 7).bytes?.count, 7, "exactly the limit is accepted")
    }
    func testOverTheLimitIsTooLargeAndNotRead() throws {
        let dir = TempDir()
        defer { dir.remove() }
        let url = dir.file("f.json")
        try Data(count: 11).write(to: url)
        let item = Incoming.read(url, id: id, limit: 10)
        XCTAssertTrue(item.tooLarge)
        XCTAssertNil(item.bytes)
    }
    func testMissingFileIsAReadFailure() {
        let item = Incoming.read(URL(fileURLWithPath: "/nonexistent/futbol-\(UUID().uuidString)"), id: nil)
        XCTAssertTrue(item.readFailed)
        XCTAssertNil(item.id)
        XCTAssertNil(item.bytes)
    }
}
