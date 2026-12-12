#if DEBUG
import Foundation
import FutbolCore

/// Demo time (task 8.6): the real clock plus a jump that the script or the manual Primary_Action
/// raises, so a Match passes in minutes.
final class DemoTime: TimeSource, @unchecked Sendable {
    private let base: TimeSource
    private(set) var offsetMs: Int64 = 0

    init(base: TimeSource) {
        self.base = base
    }

    func nowMs() -> Int64 { base.nowMs() + offsetMs }
    func epochMs() -> Int64 { base.epochMs() + offsetMs }

    func jump(_ ms: Int64) {
        if ms > 0 { offsetMs += ms }
    }

    /// Jumps forward so that `nowMs() >= target`.
    func advance(to target: Int64) { jump(target - nowMs()) }
}

/// Demo metrics: HR from `shared/fixtures/hr/match-hr.csv` and distance and speed along
/// `shared/fixtures/routes/pitch-loop.gpx`, one sample per second of Match time; the scripted
/// tour replaces them with the vector's metrics steps.
@MainActor
final class DemoMetrics: @preconcurrency MetricsPort {
    private let time: TimeSource
    private let hr: [Int]
    /// Cumulative distance (m) at each second of the route.
    private let cumulative: [Double]
    /// Set by the demo backend at the first `start()`; nil outside a Match.
    var startedAtMs: (() -> Int64?) = { nil }
    /// The scripted tour's metrics (fields accumulate as the vector steps set them).
    var scripted: MetricsSnapshot?

    init(time: TimeSource, hr: [Int], route: [(lat: Double, lon: Double)]) {
        self.time = time
        self.hr = hr.isEmpty ? [120] : hr
        var c: [Double] = [0]
        if route.count > 1 {
            for i in 1..<route.count { c.append(c[i - 1] + Self.metres(route[i - 1], route[i])) }
        }
        cumulative = c
    }

    func read() -> MetricsSnapshot {
        if var s = scripted {
            s.gps = .ok
            s.hrSensorOk = true
            if let st = startedAtMs() { s.elapsedTimeMs = time.nowMs() - st }
            return s
        }
        guard let st = startedAtMs() else {
            return MetricsSnapshot(hr: hr[0], gps: .ok, hrSensorOk: true)
        }
        let el = max(0, time.nowMs() - st)
        let sec = Int(el / 1000)
        return MetricsSnapshot(
            timerTimeMs: el, elapsedTimeMs: el, distanceM: distance(sec), hr: hr[sec % hr.count],
            avgHr: average(sec), maxHr: hr.prefix(min(sec + 1, hr.count)).max(),
            speedMps: max(0, distance(sec) - distance(max(0, sec - 1))), maxSpeedMps: nil,
            calories: Int(Double(sec) * 0.15), gps: .ok, hrSensorOk: true
        )
    }

    private func distance(_ sec: Int) -> Double {
        let n = cumulative.count
        guard n > 1, let total = cumulative.last else { return 0 }
        return Double(sec / n) * total + cumulative[sec % n]
    }

    private func average(_ sec: Int) -> Int {
        let s = hr.prefix(min(sec + 1, hr.count))
        return s.reduce(0, +) / max(1, s.count)
    }

    static func metres(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double)) -> Double {
        let r = 6_371_000.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.lat * .pi / 180) * cos(b.lat * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// `offset_s,bpm` lines after the header.
    static func parseHr(_ csv: String) -> [Int] {
        csv.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let parts = line.split(separator: ",")
            return parts.count == 2 ? Int(parts[1].trimmingCharacters(in: .whitespaces)) : nil
        }
    }

    /// The `lat`/`lon` attributes of each `<wpt>` or `<trkpt>`.
    static func parseGpx(_ gpx: String) -> [(lat: Double, lon: Double)] {
        var out: [(lat: Double, lon: Double)] = []
        for chunk in gpx.components(separatedBy: "<").dropFirst() where chunk.hasPrefix("wpt ") || chunk.hasPrefix("trkpt ") {
            if let lat = attribute("lat", chunk), let lon = attribute("lon", chunk) { out.append((lat, lon)) }
        }
        return out
    }

    private static func attribute(_ name: String, _ s: String) -> Double? {
        guard let r = s.range(of: " \(name)=\"") else { return nil }
        let rest = s[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return Double(rest[..<end])
    }
}

/// `WorkoutBackend` without HealthKit: every call succeeds and is logged, so demo mode runs the
/// real `HKRecorder` and recovery paths with no workout. There is never a session to recover.
@MainActor
final class DemoBackend: WorkoutBackend {
    static let tag = "DemoBackend"
    private let log: Logger
    var onEvent: ((BackendEvent) -> Void)?
    private(set) var calls: [String] = []
    private var saved: Set<String> = []

    init(log: Logger) {
        self.log = log
    }

    private func note(_ s: String) {
        calls.append(s)
        log.d(Self.tag, s)
    }

    func createSession() -> Bool { note("createSession"); return true }
    func begin(atEpochMs: Int64) { note("begin") }
    func pause() { note("pause") }
    func resume() { note("resume") }
    func addLap(atEpochMs: Int64) { note("addLap") }
    func addRoute(_ p: RoutePoint) {}
    func addSegments(_ s: [HealthSegment]) async -> Bool { note("addSegments"); return true }
    func addMetadata(_ m: [String: HealthValue]) async -> Bool {
        note("addMetadata")
        if case .text(let id)? = m[HealthMapping.matchId] { saved.insert(id) }
        return true
    }
    func end() { note("end") }
    func endCollection(atEpochMs: Int64) async -> Bool { note("endCollection"); return true }
    func finishWorkout() async -> Bool { note("finishWorkout"); return true }
    func finishRoute() async -> Bool { note("finishRoute"); return true }
    var builderUsable: Bool { true }
    func discard() { note("discard") }
    func close() { note("close") }
    func recoverActiveSession(_ done: @escaping @MainActor (Bool) -> Void) {
        note("recoverActiveSession")
        done(false)
    }
    func discardLateSession() {}
    func workoutExists(matchId: String) async -> Bool? { saved.contains(matchId) }
    func saveRecovered(_ r: MatchRecord, segments: [HealthSegment], laps: [Int64], metadata: [String: HealthValue]) async -> Bool {
        note("saveRecovered")
        saved.insert(r.id)
        return true
    }
}

/// In-memory settings for demo mode, so a demo never changes the user's settings.
final class DemoStore: KeyValueStore, @unchecked Sendable {
    var values: [String: Stored] = [:]
    func get(_ key: String) -> Stored? { values[key] }
    func set(_ key: String, _ value: Stored) -> Bool { values[key] = value; return true }
}

/// Start gate that never blocks (demo mode has no HealthKit).
@MainActor
final class OpenGate: StartGating {
    func check() async -> StartBlock? { nil }
    func requestAccess() {}
}

/// GPS port that does nothing (demo metrics report GPS OK).
final class DemoGps: GpsPort {
    func enable() {}
    func disable() {}
}
#endif
