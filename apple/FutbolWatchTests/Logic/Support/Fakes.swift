import Foundation
import FutbolCore
@testable import FutbolWatch

/// Manual monotonic and wall clock.
final class FakeTime: TimeSource, @unchecked Sendable {
    var now: Int64
    var epoch: Int64
    init(now: Int64 = 1_000_000, epoch: Int64 = 1_793_000_000_000) {
        self.now = now
        self.epoch = epoch
    }
    func nowMs() -> Int64 { now }
    func epochMs() -> Int64 { epoch + (now - 1_000_000) }
    func advance(_ ms: Int64) { now += ms }
}

final class FakeMetrics: MetricsPort {
    var m = MetricsSnapshot()
    func read() -> MetricsSnapshot { m }
}

/// Records every `RecorderPort` call; `finalize` and `save` results are settable.
@MainActor
final class FakeRecorder: @preconcurrency RecorderPort, RecorderExtras {
    var calls: [String] = []
    var createOk = true
    var finalizeOk = true
    var discardOk = true
    var lastFacts: MatchFacts?
    var onLost: (() -> Void)?
    var recordSource: (() -> RecordedMatch?)?
    var finalized: [RecordedMatch?] = []
    private var finalizeResult = false

    func create(_ spec: FieldSpec) -> Bool { calls.append("create"); return createOk }
    func start() { calls.append("start") }
    func stop() { calls.append("stop") }
    func addLap() { calls.append("addLap") }
    func updateFacts(_ facts: MatchFacts) { lastFacts = facts }
    func save() -> Bool { calls.append("save"); return finalizeResult }
    func discard() -> Bool { calls.append("discard"); return discardOk }
    func isRecording() -> Bool { true }
    func finalize() async -> Bool {
        calls.append("finalize")
        finalized.append(recordSource?())
        finalizeResult = finalizeOk
        return finalizeOk
    }
}

final class FakeGps: GpsPort {
    var calls: [String] = []
    func enable() { calls.append("enable") }
    func disable() { calls.append("disable") }
}

final class FakeAlerts: AlertPort {
    var calls: [String] = []
    func endOfHalf() { calls.append("endOfHalf") }
    func goalTick() { calls.append("goalTick") }
    func shootoutDecided() { calls.append("shootoutDecided") }
    func sideline(_ on: Bool) { calls.append("sideline(\(on))") }
}

final class MemoryStore: KeyValueStore {
    var values: [String: Stored] = [:]
    func get(_ key: String) -> Stored? { values[key] }
    func set(_ key: String, _ value: Stored) -> Bool { values[key] = value; return true }
}

final class MemoryJournal: JournalPort {
    var entries: [JournalEntry] = []
    var unreadable = false
    var clears = 0
    func append(_ entry: JournalEntry) -> Bool { entries.append(entry); return true }
    func readAll() -> [JournalEntry]? { unreadable ? nil : entries }
    func clear() { entries.removeAll(); clears += 1 }
}

/// Start gate whose answer is set, or held until `resume` when `hold` is true.
@MainActor
final class FakeGate: StartGating {
    var answer: StartBlock?
    var hold = false
    var checks = 0
    var accessRequests = 0
    private var pending: CheckedContinuation<StartBlock?, Never>?

    var isWaiting: Bool { pending != nil }

    func check() async -> StartBlock? {
        checks += 1
        if !hold { return answer }
        return await withCheckedContinuation { pending = $0 }
    }

    func resume(_ block: StartBlock?) {
        pending?.resume(returning: block)
        pending = nil
    }

    func requestAccess() { accessRequests += 1 }
}

/// Tick source driven by the test.
@MainActor
final class ManualTicker: Ticking {
    private var tick: (@MainActor @Sendable () -> Void)?
    var starts = 0
    var stops = 0
    var isRunning: Bool { tick != nil }
    func start(_ tick: @escaping @MainActor @Sendable () -> Void) { starts += 1; self.tick = tick }
    func stop() { stops += 1; tick = nil }
    func fire() { tick?() }
}

/// The fakes of one `MatchHost`.
@MainActor
final class HostRig {
    let time = FakeTime()
    let metrics = FakeMetrics()
    let recorder = FakeRecorder()
    let gps = FakeGps()
    let alerts = FakeAlerts()
    let store = MemoryStore()
    let journal = MemoryJournal()
    let lines = LogLines()
    let gate = FakeGate()
    let ticker = ManualTicker()
    var unlocks = 0
    var outbox: Outbox?
    var samples: SampleLog?

    func environment() -> WatchEnvironment {
        var env = WatchEnvironment(
            time: time, metrics: metrics, recorder: recorder, gps: gps, alerts: alerts,
            unlockCue: { [weak self] in self?.unlocks += 1 }, store: store, journal: journal,
            log: lines.logger(), startGate: gate, ticker: ticker
        )
        env.outbox = outbox
        env.samples = samples
        return env
    }

    func host() -> MatchHost { MatchHost(env: environment()) }

    /// Waits until pending main-actor tasks have run (gate answers, Save tasks).
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}
