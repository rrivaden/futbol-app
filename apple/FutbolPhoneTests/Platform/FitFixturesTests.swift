// Task 9.31 (Requirements 21.3, 21.4, 21.7, 21.8; Android `FitFixturesTest.kt`): every
// `shared/fixtures/fit/` file decoded by the real Garmin FIT Swift SDK (`FitSdkDecoder`) through
// `FitImporter`. Mac only (hosted in FutbolPhone, which links FITSwiftSDK). Directory driven: the
// fixtures are bundled flat into the Debug app (project.yml), and every `.fit` other than the
// three synthetic negatives must have a `.expected.json` and map to that Match_Record apart
// from `id`, the same files Android compares against. The recorded fixtures of task 6.20 are
// picked up when they land; until then only the negatives run.
import Foundation
import FutbolCore
import XCTest
@testable import FutbolPhone

@MainActor
final class FitFixturesTests: XCTestCase {
    private static let negatives: Set<String> = ["not-futbol.fit", "corrupt-crc.fit", "truncated.fit"]
    private let io = MemoryStoreIo()
    private lazy var store = MatchStore(io: io, log: PhoneLog { _, _, _ in })

    /// The bundled `.fit` files of the host app, by file name.
    private func fitFiles() -> [String: URL] {
        var out: [String: URL] = [:]
        for sub in [nil, "fit"] as [String?] {
            for u in Bundle.main.urls(forResourcesWithExtension: "fit", subdirectory: sub) ?? [] {
                out[u.lastPathComponent] = u
            }
        }
        return out
    }
    private func file(_ name: String) throws -> URL {
        try XCTUnwrap(fitFiles()[name], "\(name) not bundled in FutbolPhone (project.yml fixture resources)")
    }
    private func `import`(_ url: URL, limit: Int = FitImporter.defaultLimitBytes) async -> ImportResult {
        await FitImporter(store: store, log: PhoneLog { _, _, _ in }, decoder: FitSdkDecoder(), limitBytes: limit)
            .import(FileFitSource(url: url))
    }
    /// The expected file has no `id`; the actual id is inserted so the codec validates it too.
    private func expectedRecord(_ url: URL, id: String) throws -> MatchRecord {
        let text = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(text.hasPrefix("{"), "\(url.lastPathComponent): not a JSON object")
        let withId = "{\"id\":\"\(id)\"," + text.dropFirst()
        guard case .ok(let r) = MatchRecordCodec.decode(Data(withId.utf8)) else {
            throw NSError(domain: "FitFixturesTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) rejected"])
        }
        return r
    }

    func testEveryRecordedFixtureMatchesItsExpectedRecord() async throws {
        let files = fitFiles()
        XCTAssertTrue(Self.negatives.isSubset(of: Set(files.keys)), "bundled: \(files.keys.sorted())")
        var compared = 0
        for name in files.keys.sorted() where !Self.negatives.contains(name) {
            let base = String(name.dropLast(4))
            let expected = try XCTUnwrap(
                Bundle.main.url(forResource: base + ".expected", withExtension: "json"),
                "\(name) has no \(base).expected.json"
            )
            let r = await `import`(files[name]!)
            guard case .imported(let id, _) = r else {
                XCTFail("\(name): \(r)")
                continue
            }
            let actual = try XCTUnwrap(store.get(id))
            XCTAssertEqual(actual, try expectedRecord(expected, id: id), name)
            compared += 1
        }
        if compared == 0 {
            print("FitFixturesTests: no recorded fixture yet (task 6.20); only the negatives ran")
        }
    }

    func testNotFutbol() async throws {
        let r = await `import`(try file("not-futbol.fit"))
        XCTAssertEqual(r, .notFutbol)
        XCTAssertTrue(io.list().isEmpty)
    }

    func testCorruptCrc() async throws {
        let r = await `import`(try file("corrupt-crc.fit"))
        XCTAssertEqual(r, .failed("integrity"))
        XCTAssertEqual(r.toastText, "Import failed")
    }

    func testTruncated() async throws {
        let r = await `import`(try file("truncated.fit"))
        guard case .failed = r else { return XCTFail("\(r)") }
        XCTAssertEqual(r.toastText, "Import failed")
        XCTAssertTrue(io.list().isEmpty)
    }

    /// The injected limit: a real fixture over 1 KiB is refused before decoding.
    func testInjectedLimit() async throws {
        let url = try file("not-futbol.fit")
        let size = try XCTUnwrap(FileFitSource(url: url).size())
        let over = await `import`(url, limit: Int(size) - 1)
        XCTAssertEqual(over, .failed("too_large"))
        let at = await `import`(url, limit: Int(size))
        XCTAssertEqual(at, .notFutbol)
    }
}
