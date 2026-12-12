import Foundation

// Ports used while MatchController.restore replays the Match_Journal (design "Match_Journal and
// recovery", "Replay"): replay never creates a second platform workout, never vibrates, never
// moves the GPS and never appends to the journal again.

/// Replay metrics: returns the entry's `m`.
final class ReplayMetrics: MetricsPort {
    var m = MetricsSnapshot()
    func read() -> MetricsSnapshot { m }
}

/// Recorder that does nothing; create, save and discard succeed.
final class InertRecorder: RecorderPort {
    func create(_ spec: FieldSpec) -> Bool { true }
    func start() {}
    func stop() {}
    func addLap() {}
    func updateFacts(_ facts: MatchFacts) {}
    func save() -> Bool { true }
    func discard() -> Bool { true }
    func isRecording() -> Bool { true }
}

final class InertGps: GpsPort {
    func enable() {}
    func disable() {}
}

final class InertAlerts: AlertPort {
    func endOfHalf() {}
    func goalTick() {}
    func shootoutDecided() {}
    func sideline(_ on: Bool) {}
}

final class InertJournal: JournalPort {
    func append(_ entry: JournalEntry) -> Bool { true }
    func readAll() -> [JournalEntry]? { [] }
    func clear() {}
}
