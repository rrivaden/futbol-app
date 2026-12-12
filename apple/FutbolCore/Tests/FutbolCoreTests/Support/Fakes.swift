import Foundation
@testable import FutbolCore

// Test fakes for the Core ports, ported from garmin/test/Fakes.mc. Typical wiring:
//   let time = FakeTime(0)
//   let rec = FakeRecorder(time)
//   let met = FakeMetrics(rec)
// FakeMetrics.read() reports the recorder's session timer, which advances with FakeTime only
// while the recorder is started, and elapsedTimeMs counted from create().
// Differences from Garmin: the recorder fields are one MatchFacts (updateFacts); `facts`,
// `factsAtLapClose` and `updateFactsCount` replace the per-field values, `closedLaps`,
// `closedLapTimes` and `refreshCount`. The H-latch device model (`deviceLaps`,
// `externalLapClose`) is Garmin only and not ported.

/// Manually advanced monotonic clock; the wall clock is `epochBaseMs + now`.
final class FakeTime: TimeSource {
    static let epochBaseMs: Int64 = 1_793_000_000_000
    var now: Int64

    init(_ startMs: Int64 = 0) {
        now = startMs
    }

    func nowMs() -> Int64 { now }
    func epochMs() -> Int64 { Self.epochBaseMs + now }

    func advance(_ ms: Int64) {
        now += ms
    }
}

/// Recorder fake: lifecycle call log, started flag, session timer accounting, facts history and
/// configurable create/save/discard failure.
final class FakeRecorder: RecorderPort {
    private let time: FakeTime
    // Configurable failures: the call is logged, returns false and changes nothing.
    var failCreate = false
    var failSave = false
    var failDiscard = false
    /// One-shot failure (vector `do: recorderFails`): the next create, save or discard returns false.
    var failNext = false
    /// Lifecycle calls in order: "create", "start", "stop", "addLap", "save", "discard".
    private(set) var calls: [String] = []
    private(set) var started = false
    private(set) var recording = false
    private(set) var saved = false
    private(set) var discarded = false
    /// The spec passed to the last successful create (Garmin `createdFields`).
    private(set) var createdSpec: FieldSpec?
    /// Last facts passed to updateFacts (nil until set). Not logged in `calls`.
    private(set) var facts: MatchFacts?
    /// Number of updateFacts calls (Garmin `refreshCount` and the field-setter calls).
    private(set) var updateFactsCount = 0
    /// The current `facts` at each lap close: every addLap() and a successful save().
    private(set) var factsAtLapClose: [MatchFacts?] = []
    private var timerAccumMs: Int64 = 0
    private var startedAtMs: Int64 = 0
    /// `nowMs` of the first create(); recovery sets it from the kickoff entry's t (design Ports).
    var createdAtMs: Int64?

    init(_ time: FakeTime) {
        self.time = time
    }

    private func takeFailNext() -> Bool {
        let f = failNext
        failNext = false
        return f
    }

    func create(_ spec: FieldSpec) -> Bool {
        calls.append("create")
        if takeFailNext() || failCreate { return false }
        createdSpec = spec
        recording = true
        started = false
        saved = false
        discarded = false
        timerAccumMs = 0
        createdAtMs = time.nowMs()
        return true
    }

    func start() {
        calls.append("start")
        if recording && !started {
            started = true
            startedAtMs = time.nowMs()
        }
    }

    func stop() {
        calls.append("stop")
        stopTimer()
    }

    func addLap() {
        calls.append("addLap")
        factsAtLapClose.append(facts)
    }

    func updateFacts(_ facts: MatchFacts) {
        updateFactsCount += 1
        self.facts = facts
    }

    func save() -> Bool {
        calls.append("save")
        if takeFailNext() || failSave || !recording { return false }
        stopTimer()
        factsAtLapClose.append(facts)
        recording = false
        saved = true
        return true
    }

    func discard() -> Bool {
        calls.append("discard")
        if takeFailNext() || failDiscard || !recording { return false }
        stopTimer()
        recording = false
        discarded = true
        return true
    }

    func isRecording() -> Bool { recording }

    /// Session timer: advances only while started.
    func timerMs() -> Int64 { started ? timerAccumMs + (time.nowMs() - startedAtMs) : timerAccumMs }

    /// Time since create(), nil before any session.
    func elapsedMs() -> Int64? { createdAtMs.map { time.nowMs() - $0 } }

    /// Number of times `name` appears in the call log.
    func count(_ name: String) -> Int { calls.filter { $0 == name }.count }

    private func stopTimer() {
        if started {
            timerAccumMs += time.nowMs() - startedAtMs
            started = false
        }
    }
}

/// Metrics fake. timerTimeMs/elapsedTimeMs come from the linked FakeRecorder; every other
/// field is set by the test. `nullInfo` gives a snapshot with every optional field nil.
final class FakeMetrics: MetricsPort {
    private let rec: FakeRecorder
    var nullInfo = false
    var distanceM: Double?
    var hr: Int?
    var avgHr: Int?
    var maxHr: Int?
    var speedMps: Double?
    var maxSpeedMps: Double?
    var calories: Int?
    var gps: GpsQuality = .none
    var hrSensorOk: Bool?
    /// Number of read() calls.
    private(set) var readCount = 0

    init(_ rec: FakeRecorder) {
        self.rec = rec
    }

    /// Copies every metric value of `other` (the vector `restore` do).
    func copyValues(from other: FakeMetrics) {
        nullInfo = other.nullInfo
        distanceM = other.distanceM
        hr = other.hr
        avgHr = other.avgHr
        maxHr = other.maxHr
        speedMps = other.speedMps
        maxSpeedMps = other.maxSpeedMps
        calories = other.calories
        gps = other.gps
        hrSensorOk = other.hrSensorOk
    }

    func read() -> MetricsSnapshot {
        readCount += 1
        if nullInfo { return MetricsSnapshot() }
        return MetricsSnapshot(
            timerTimeMs: rec.timerMs(), elapsedTimeMs: rec.elapsedMs(), distanceM: distanceM, hr: hr,
            avgHr: avgHr, maxHr: maxHr, speedMps: speedMps, maxSpeedMps: maxSpeedMps, calories: calories,
            gps: gps, hrSensorOk: hrSensorOk
        )
    }
}

/// GPS fake: enabled flag plus call counts.
final class FakeGps: GpsPort {
    private(set) var enabled = false
    private(set) var enableCalls = 0
    private(set) var disableCalls = 0

    func enable() {
        enableCalls += 1
        enabled = true
    }

    func disable() {
        disableCalls += 1
        enabled = false
    }
}

/// Alert fake: a count per cue.
final class FakeAlerts: AlertPort {
    private(set) var endOfHalfCount = 0
    private(set) var goalTickCount = 0
    private(set) var shootoutDecidedCount = 0
    private(set) var sidelineOnCount = 0
    private(set) var sidelineOffCount = 0

    func endOfHalf() { endOfHalfCount += 1 }
    func goalTick() { goalTickCount += 1 }
    func shootoutDecided() { shootoutDecidedCount += 1 }
    func sideline(_ on: Bool) {
        if on { sidelineOnCount += 1 } else { sidelineOffCount += 1 }
    }
}

/// In-memory store (Garmin `MemoryStore`). `failWrites` makes set() return false without
/// storing; `unreadable` makes get() return nil, as a store that cannot read. Tests may seed
/// `data` directly, for example with wrong-case values.
final class MemoryStore: KeyValueStore {
    var failWrites = false
    var unreadable = false
    private(set) var writeCount = 0
    var data: [String: Stored] = [:]

    func get(_ key: String) -> Stored? {
        if unreadable { return nil }
        return data[key]
    }

    func set(_ key: String, _ value: Stored) -> Bool {
        writeCount += 1
        if failWrites { return false }
        data[key] = value
        return true
    }
}

/// In-memory journal. `failAppend` makes every append fail; `failNext` makes the next one fail
/// once (vector do `journalFails`); `unreadable` makes readAll() nil.
final class FakeJournal: JournalPort {
    var failAppend = false
    var failNext = false
    var unreadable = false
    var entries: [JournalEntry] = []
    private(set) var appendCount = 0
    private(set) var clearCount = 0

    func append(_ entry: JournalEntry) -> Bool {
        appendCount += 1
        if failNext {
            failNext = false
            return false
        }
        if failAppend { return false }
        entries.append(entry)
        return true
    }

    func readAll() -> [JournalEntry]? { unreadable ? nil : entries }

    func clear() {
        clearCount += 1
        entries.removeAll()
    }
}

/// Logger fake: keeps every line as "<level>/<tag>: <msg>".
final class FakeLogger: Logger {
    private(set) var lines: [String] = []

    func e(_ tag: String, _ msg: String) { lines.append("E/\(tag): \(msg)") }
    func w(_ tag: String, _ msg: String) { lines.append("W/\(tag): \(msg)") }
    func i(_ tag: String, _ msg: String) { lines.append("I/\(tag): \(msg)") }
    func d(_ tag: String, _ msg: String) { lines.append("D/\(tag): \(msg)") }

    /// Number of lines at `level` ("E", "W", "I" or "D").
    func count(_ level: String) -> Int { lines.filter { $0.hasPrefix(level + "/") }.count }
}
