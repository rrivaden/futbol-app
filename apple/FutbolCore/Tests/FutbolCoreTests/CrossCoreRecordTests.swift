// Task 7.7 (Requirement 9.6): a record encoded by the Android_Core test suite into
// shared/fixtures/match-record/generated/ (git-ignored, `generated-NNN.json`, written by
// MatchRecordPropertyTest) decodes in the Apple_Core. Every Android file there must pass the
// validator, decode, and survive decode(encode(decoded)). With no Android file the test fails
// with "run scripts/android.sh core-test first", so a missing input never passes silently.
// scripts/apple.sh core-test(-docker) skips testAndroidRecords; cross-core-test(-docker) runs it.
// The other direction: MatchRecordPropertyTests writes `apple-p3-NN.json` into the same
// directory, and the Android CrossCoreRecordTest (scripts/android.sh cross-core-test) decodes them.
import Foundation
import XCTest
@testable import FutbolCore

final class CrossCoreRecordTests: XCTestCase {
    /// Validates and decodes every *.json file in `dir` (optionally skipping a prefix) and checks
    /// that the decoded record re-encodes to the same record; each failure as `<file>: <rule>`.
    static func checkRecords(in dir: URL, excludingPrefix: String?) -> (count: Int, failures: [String]) {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { name in name.hasSuffix(".json") && !(excludingPrefix.map { name.hasPrefix($0) } ?? false) }
            .sorted()
        var failures: [String] = []
        for n in names {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(n)) else {
                failures.append("\(n): unreadable")
                continue
            }
            switch MatchRecordCodec.decode(data) {
            case .ok(let r):
                if MatchRecordCodec.decode(MatchRecordCodec.encode(r)) != .ok(r) { failures.append("\(n): re-encode round trip") }
            case .rejected(let rule): failures.append("\(n): \(rule)")
            }
        }
        return (names.count, failures)
    }

    func testAndroidRecords() throws {
        let gen = try SharedPaths.sharedDir().appendingPathComponent("fixtures/match-record/generated")
        let (count, failures) = Self.checkRecords(in: gen, excludingPrefix: "apple-")
        guard count > 0 else {
            print("cross-core: no Android record in \(gen.path)")
            return XCTFail("run scripts/android.sh core-test first")
        }
        print("cross-core: checked \(count) Android records")
        for f in failures { XCTFail("Android record rejected: \(f)") }
    }

    func testAppleRecordsThroughSamePath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("futbol-cross-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (i, r) in p3Records(seeds: P3_FIXED_SEEDS).enumerated() {
            try MatchRecordCodec.encode(r).write(to: dir.appendingPathComponent(String(format: "apple-p3-%02d.json", i)))
        }
        let (count, failures) = Self.checkRecords(in: dir, excludingPrefix: nil)
        XCTAssertEqual(count, 5)
        XCTAssertEqual(failures, [])
        // An empty directory reports no file (the case that makes testAndroidRecords fail).
        let empty = dir.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertEqual(Self.checkRecords(in: empty, excludingPrefix: "apple-").count, 0)
    }
}
