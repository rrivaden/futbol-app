// Task 7.1 (Requirements 1.2, 1.4): the Apple_Core imports Foundation only, so it builds for
// watchOS, iOS, macOS and Linux. SharedPaths finds shared/ from #filePath or FUTBOL_SHARED_DIR.
import Foundation
import XCTest
@testable import FutbolCore

final class CoreIsolationTests: XCTestCase {
    func testSourcesImportFoundationOnly() throws {
        let src = try SharedPaths.repoDir().appendingPathComponent("apple/FutbolCore/Sources/FutbolCore")
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: src.path, isDirectory: &isDir) && isDir.boolValue, "missing \(src.path)")
        guard let walker = FileManager.default.enumerator(atPath: src.path) else { return XCTFail("cannot list \(src.path)") }
        var files = 0
        for case let rel as String in walker where rel.hasSuffix(".swift") {
            files += 1
            let text = try String(contentsOf: src.appendingPathComponent(rel), encoding: .utf8)
            for line in text.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix("import ") || t.hasPrefix("@_exported import ") || t.hasPrefix("@testable import ") else { continue }
                XCTAssertEqual(t, "import Foundation", "\(rel): \(t)")
            }
        }
        XCTAssertGreaterThan(files, 0, "no .swift file under \(src.path)")
    }
}

final class SharedPathsTests: XCTestCase {
    func testDefaultFindsRepo() throws {
        let def = try SharedPaths.defaultSharedDir()
        XCTAssertTrue(FileManager.default.fileExists(atPath: def.appendingPathComponent("vectors/README.md").path))
        if let env = ProcessInfo.processInfo.environment["FUTBOL_SHARED_DIR"], !env.isEmpty {
            XCTAssertEqual(
                URL(fileURLWithPath: env).resolvingSymlinksInPath().standardizedFileURL.path,
                def.resolvingSymlinksInPath().standardizedFileURL.path
            )
        }
    }

    func testMissingSharedFails() {
        XCTAssertThrowsError(try SharedPaths.defaultSharedDir(filePath: "/nonexistent/a/b/c.swift"))
    }
}
