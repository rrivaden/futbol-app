// Task 7.7 (Requirement 9.6): a record encoded by the Android_Core test suite into
// shared/fixtures/match-record/generated/ (git-ignored) decodes in the Apple_Core. Branches, in
// order: (1) any non-`apple-` *.json file there is validated and decoded; (2) none: tasks.md
// decides; (3) task 4.12 not done: a visible skip; (4) done: fail with "run scripts/android.sh
// core-test first", so a missing input never passes silently. The other direction (Android
// reading the Apple records) is not written in this phase (android/ is off limits).
import Foundation
import XCTest
@testable import FutbolCore

final class CrossCoreRecordTests: XCTestCase {
    /// Validates and decodes every *.json file in `dir` (optionally skipping a prefix); each
    /// failure as `<file>: <rule>`.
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
            case .ok: break
            case .rejected(let rule): failures.append("\(n): \(rule)")
            }
        }
        return (names.count, failures)
    }

    /// The marker of task `id` in tasks.md (`  - [x] 4.12 ...`): true for x, false for any other
    /// marker, nil when no line matches.
    static func taskDone(_ tasksText: String, id: String) -> Bool? {
        let escaped = NSRegularExpression.escapedPattern(for: id)
        guard let re = try? NSRegularExpression(pattern: "^  - \\[(.)\\] \(escaped) ", options: [.anchorsMatchLines]),
              let m = re.firstMatch(in: tasksText, range: NSRange(tasksText.startIndex..., in: tasksText)),
              let r = Range(m.range(at: 1), in: tasksText) else { return nil }
        return tasksText[r] == "x"
    }

    func testTaskDoneParser() {
        XCTAssertEqual(Self.taskDone("a\n  - [ ] 4.12 Something\n", id: "4.12"), false)
        XCTAssertEqual(Self.taskDone("  - [-] 4.12 Something", id: "4.12"), false)
        XCTAssertEqual(Self.taskDone("x\n  - [x] 4.12 Something", id: "4.12"), true)
        XCTAssertNil(Self.taskDone("  - [x] 4.11 Other", id: "4.12"))
        XCTAssertNil(Self.taskDone("  - [x] 4.120 Near miss", id: "4.12"))
    }

    func testAndroidRecords() throws {
        let gen = try SharedPaths.sharedDir().appendingPathComponent("fixtures/match-record/generated")
        let (count, failures) = Self.checkRecords(in: gen, excludingPrefix: "apple-")
        if count > 0 {
            print("cross-core: checked \(count) Android records")
            for f in failures { XCTFail("Android record rejected: \(f)") }
            return
        }
        let tasks = try SharedPaths.repoDir().appendingPathComponent(".kiro/specs/multi-platform-watch-apps/tasks.md")
        guard let text = try? String(contentsOf: tasks, encoding: .utf8) else {
            return XCTFail("cannot read \(tasks.path)")
        }
        guard let done = Self.taskDone(text, id: "4.12") else { return XCTFail("no task 4.12 line in tasks.md") }
        if !done {
            print("cross-core: waits for task 4.12")
            throw XCTSkip("cross-core check waits for task 4.12 (Android P3 records)")
        }
        print("cross-core: no Android records")
        XCTFail("no Android record in \(gen.path): run scripts/android.sh core-test first")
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
    }
}
