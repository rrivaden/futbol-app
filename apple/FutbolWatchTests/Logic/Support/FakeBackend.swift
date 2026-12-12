import Foundation
import FutbolCore
@testable import FutbolWatch

/// `WorkoutBackend` that records calls; steps listed in `failOnce` fail on their first call.
@MainActor
final class FakeBackend: WorkoutBackend {
    var onEvent: ((BackendEvent) -> Void)?
    var calls: [String] = []
    var createOk = true
    var failOnce: Set<String> = []
    var builderUsable = true
    var existing: Set<String> = []
    var existsQueryFails = false
    var saveRecoveredOk = true
    var segments: [HealthSegment] = []
    var metadata: [String: HealthValue] = [:]
    var route: [RoutePoint] = []
    var saved: [(record: MatchRecord, segments: [HealthSegment], laps: [Int64], metadata: [String: HealthValue])] = []
    /// Recovery: the pending `recoverActiveSession` callback, answered by `deliverSession`.
    private var recoverDone: (@MainActor (Bool) -> Void)?
    var recoverAsked = 0

    private func step(_ name: String) -> Bool {
        calls.append(name)
        if failOnce.contains(name) {
            failOnce.remove(name)
            return false
        }
        return true
    }

    func createSession() -> Bool { calls.append("createSession"); return createOk }
    func begin(atEpochMs: Int64) { calls.append("begin") }
    func pause() { calls.append("pause") }
    func resume() { calls.append("resume") }
    func addLap(atEpochMs: Int64) { calls.append("addLap") }
    func addRoute(_ p: RoutePoint) { route.append(p) }
    func addSegments(_ s: [HealthSegment]) async -> Bool {
        let ok = step("addSegments")
        if ok { segments = s }
        return ok
    }
    func addMetadata(_ m: [String: HealthValue]) async -> Bool {
        let ok = step("addMetadata")
        if ok { metadata = m }
        return ok
    }
    func end() { calls.append("end") }
    func endCollection(atEpochMs: Int64) async -> Bool { step("endCollection") }
    func finishWorkout() async -> Bool { step("finishWorkout") }
    func finishRoute() async -> Bool { step("finishRoute") }
    func discard() { calls.append("discard") }
    func close() { calls.append("close") }
    func recoverActiveSession(_ done: @escaping @MainActor (Bool) -> Void) {
        recoverAsked += 1
        recoverDone = done
    }
    /// Answers the pending recovery request (true: a session was adopted).
    func deliverSession(_ adopted: Bool) {
        let d = recoverDone
        recoverDone = nil
        d?(adopted)
    }
    var isAskingForSession: Bool { recoverDone != nil }
    func discardLateSession() { calls.append("discardLateSession") }
    func workoutExists(matchId: String) async -> Bool? {
        calls.append("workoutExists")
        return existsQueryFails ? nil : existing.contains(matchId)
    }
    func saveRecovered(_ r: MatchRecord, segments: [HealthSegment], laps: [Int64], metadata: [String: HealthValue]) async -> Bool {
        calls.append("saveRecovered")
        if !saveRecoveredOk { return false }
        saved.append((r, segments, laps, metadata))
        existing.insert(r.id)
        return true
    }
}

/// Finds `shared/` from `FUTBOL_SHARED_DIR` or by walking up from this file.
enum TestShared {
    static func dir(filePath: String = #filePath) -> URL {
        if let env = ProcessInfo.processInfo.environment["FUTBOL_SHARED_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        var d = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        while d.path != "/" {
            if FileManager.default.fileExists(atPath: d.appendingPathComponent("shared/vectors/README.md").path) {
                return d.appendingPathComponent("shared")
            }
            d = d.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: "shared")
    }

    static func data(_ relative: String) throws -> Data {
        try Data(contentsOf: dir().appendingPathComponent(relative))
    }

    static func record(_ name: String) throws -> MatchRecord {
        let data = try self.data("fixtures/match-record/\(name)")
        guard case .ok(let r) = MatchRecordCodec.decode(data) else {
            throw NSError(domain: "TestShared", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name) is not valid"])
        }
        return r
    }
}
