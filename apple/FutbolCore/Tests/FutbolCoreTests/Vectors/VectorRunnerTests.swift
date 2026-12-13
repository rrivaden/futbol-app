// Feature: multi-platform-watch-apps, Property 1: Vectors pass (this runner is the property test)
import Foundation
import XCTest
@testable import FutbolCore

/// Vector_Runner (task 7.4, Requirements 2.4, 11.4, 11.6; design Property 1): runs every
/// Behaviour_Vector in `shared/vectors` that targets `apple`. XCTest has no dynamic tests, so one
/// test runs them all and reports each mismatch as `<file> / <id> step <n> <what>: expected X got
/// Y` (`case <n>` for table kinds). A malformed vector fails as `<file>#<index> malformed:
/// <pointer> <msg>` and the other vectors still run. A kind without an executor fails; it is
/// never skipped.
final class VectorRunnerTests: XCTestCase {
    /// Vectors whose behaviour is not implemented yet (id -> plan item). Empty since plan item 11.
    /// A listed vector runs and is reported as pending; a listed id missing from the files, or a
    /// listed vector that passes, fails the run, so the list cannot go stale.
    static let pendingImplementation: [String: Int] = [:]

    /// Kinds whose executor arrives in phase 9.
    static let laterKinds: Set<String> = ["heatMap"]

    struct Report {
        var ran = 0
        var pending: [String] = []
        var skipped: [String] = []
        var failures: [String] = []
    }

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        if laterKinds.contains(v.kind) {
            return { ["\(v.id): kind \(v.kind) not implemented (phase 9)"] }
        }
        switch v.kind {
        case "match": return try MatchExecutor.prepare(v)
        case "present": return try PresentExecutor.prepare(v)
        case "settingsPush": return try SettingsPushExecutor.prepare(v)
        case "liveStatus": return try LiveStatusExecutor.prepare(v)
        default: return try TableExecutors.prepare(v)
        }
    }

    /// Runs the entries; `pending` maps ids to their plan item.
    static func run(_ entries: [VectorLoader.Entry], pending: [String: Int]) -> Report {
        var rep = Report()
        var seenPending = Set<String>()
        for e in entries {
            switch e {
            case .malformed(let m):
                rep.failures.append(m.label)
            case .loaded(let v):
                if pending[v.id] != nil { seenPending.insert(v.id) }
                if !v.targets.contains(VectorLoader.target) {
                    rep.skipped.append(v.id)
                    continue
                }
                let where_ = "\(v.file) / \(v.id)"
                let mismatches: [String]
                do {
                    mismatches = try prepare(v)()
                } catch let err as VectorFormatError {
                    rep.failures.append((v.single ? v.file : "\(v.file)#\(v.index)") + " malformed: \(err.pointer) \(err.msg)")
                    continue
                } catch {
                    rep.failures.append("\(where_) error: \(error)")
                    continue
                }
                if let item = pending[v.id] {
                    rep.pending.append(v.id)
                    if mismatches.isEmpty {
                        rep.failures.append("\(where_) passes but is listed as pending (item \(item)): remove it from pendingImplementation")
                    } else {
                        print("pending (item \(item)): \(v.id)")
                    }
                    continue
                }
                rep.ran += 1
                rep.failures += mismatches.map { "\(v.file) / \($0)" }
            }
        }
        for id in pending.keys.sorted() where !seenPending.contains(id) {
            rep.failures.append("pendingImplementation lists \(id), which is in no vector file")
        }
        rep.skipped.sort()
        return rep
    }

    func testAppleVectors() throws {
        let dir = try SharedPaths.vectorsDir()
        let strings = try SharedPaths.repoDir().appendingPathComponent("garmin/resources/strings/strings.xml")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path), "missing \(dir.path)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: strings.path), "missing \(strings.path)")
        let rep = Self.run(try VectorLoader.load(dir), pending: Self.pendingImplementation)
        print("Vector_Runner: ran \(rep.ran), pending \(rep.pending.count), skipped \(rep.skipped.count) (no apple target): \(rep.skipped.joined(separator: ", "))")
        for f in rep.failures { XCTFail(f) }
        XCTAssertGreaterThanOrEqual(rep.ran, 1, "no vector targets apple under \(dir.path)")
    }
}
