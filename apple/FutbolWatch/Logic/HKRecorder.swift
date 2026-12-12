import Foundation
import FutbolCore

/// `RecorderPort` of the Watch_App (design `HKRecorder` row), over a `WorkoutBackend`.
///
/// - `create`: synchronous; false only when the session cannot be created ("Can't start").
/// - First `start()`: `startActivity` + `beginCollection`, and `startedAtMs` (handed to
///   `HKMetrics`, design "Ports"). Later `start()`: `resume()`. `stop()`: `pause()`, so the
///   session stays paused, not ended, through Summary and the Save menu (Requirement 4.1).
/// - `addLap()`: a `.lap` event at now. `updateFacts`: cached for the workout metadata.
/// - Save is two-phase: `MatchHost` awaits `finalize()`, then the Core's `onSaveChosen()` calls
///   `save()`, which returns the finalize result. `finalize()` records each step it completed,
///   so a retry continues after the last one: segments, workout metadata, `end`,
///   `endCollection`, `finishWorkout`, `finishRoute`, the record into the Outbox as `pending`.
/// - Without a usable live builder (a Match recovered with no session, or lost with a builder
///   that cannot finish) `finalize()` saves the record with a non-live builder instead
///   (`saveRecorded`), skipping the write when a workout with this `FutbolMatchId` exists.
/// - `discard()`: `end` + `discardWorkout`, and the `held` record is deleted.
/// - A backend failure or an `.ended` this recorder did not ask for calls `onLost` (the host
///   calls `controller.onRecorderLost()`); `finalize()` and `discard()` set the own-end flag
///   before `end()`, so their `.ended` is not a loss.
@MainActor
final class HKRecorder: @preconcurrency RecorderPort, RecorderExtras {
    static let tag = "HKRecorder"

    enum Step: Int, CaseIterable, Comparable, Sendable {
        case segments, metadata, end, endCollection, finishWorkout, finishRoute, outbox
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    private let backend: WorkoutBackend
    private let time: TimeSource
    private let metrics: HKMetrics?
    private let outbox: Outbox?
    private let log: Logger

    var onLost: (() -> Void)?
    var recordSource: (() -> RecordedMatch?)?

    /// True while this recorder owns a session (created, or adopted by recovery).
    private(set) var live = false
    private(set) var startedAtMs: Int64?
    private(set) var lost = false
    private var ownEnd = false
    private var facts: MatchFacts?
    private(set) var done: Set<Step> = []
    private var finalizeOk = false

    init(backend: WorkoutBackend, time: TimeSource, metrics: HKMetrics?, outbox: Outbox?, log: Logger) {
        self.backend = backend
        self.time = time
        self.metrics = metrics
        self.outbox = outbox
        self.log = log
        backend.onEvent = { [weak self] e in self?.backendEvent(e) }
    }

    // MARK: - RecorderPort

    func create(_ spec: FieldSpec) -> Bool {
        MainThread.check()
        reset()
        if !backend.createSession() {
            log.e(Self.tag, "workout session could not be created")
            return false
        }
        live = true
        return true
    }

    func start() {
        MainThread.check()
        guard live else { return }
        if startedAtMs == nil {
            let now = time.nowMs()
            startedAtMs = now
            metrics?.matchStarted(at: now)
            backend.begin(atEpochMs: time.epochMs())
        } else {
            backend.resume()
        }
    }

    func stop() {
        MainThread.check()
        if live && !lost { backend.pause() }
    }

    func addLap() {
        MainThread.check()
        if live && !lost { backend.addLap(atEpochMs: time.epochMs()) }
    }

    func updateFacts(_ facts: MatchFacts) { self.facts = facts }

    /// Phase 2 of Save: the result of the last `finalize()`; on success the recorder resets.
    func save() -> Bool {
        MainThread.check()
        let ok = finalizeOk
        if ok { finished() }
        return ok
    }

    func discard() -> Bool {
        MainThread.check()
        if live {
            ownEnd = true
            backend.discard()
        }
        if let rm = recordSource?() { outbox?.deleteHeld(MatchIds.string(rm.id)) }
        finished()
        return true
    }

    func isRecording() -> Bool { live }

    // MARK: - Recovery

    /// Recovery found the running session: own it, with `startedAtMs` from the kickoff entry.
    func adopt(startedAtMs: Int64) {
        reset()
        live = true
        self.startedAtMs = startedAtMs
        metrics?.matchStarted(at: startedAtMs)
    }

    /// Recovery found no session: the Match is only in the Outbox (`held`); Save uses a
    /// non-live builder. Metrics still count Elapsed from the kickoff.
    func recoveredWithoutSession(startedAtMs: Int64) {
        reset()
        self.startedAtMs = startedAtMs
        metrics?.matchStarted(at: startedAtMs)
    }

    // MARK: - Save phase 1

    func finalize() async -> Bool {
        MainThread.check()
        finalizeOk = false
        guard let rm = recordSource?() else {
            log.e(Self.tag, "finalize: no Match_Record")
            return false
        }
        if !live || (lost && !backend.builderUsable) {
            finalizeOk = await saveRecorded(rm)
            return finalizeOk
        }
        let id = MatchIds.string(rm.id)
        for step in Step.allCases where !done.contains(step) {
            let ok: Bool
            switch step {
            case .segments:
                ok = await backend.addSegments(HealthMapping.segments(rm.record))
            case .metadata:
                let f = facts ?? HealthMapping.facts(from: rm.record)
                ok = await backend.addMetadata(HealthMapping.workoutMetadata(f, matchId: id, endReason: rm.record.endReason))
            case .end:
                ownEnd = true
                backend.end()
                ok = true
            case .endCollection:
                ok = await backend.endCollection(atEpochMs: time.epochMs())
            case .finishWorkout:
                ok = await backend.finishWorkout()
            case .finishRoute:
                ok = await backend.finishRoute()
            case .outbox:
                ok = outbox?.write(id, rm.data, .pending) ?? true
            }
            if !ok {
                log.e(Self.tag, "finalize step \(step) failed")
                return false
            }
            done.insert(step)
        }
        finalizeOk = true
        return true
    }

    /// Saves a recorded Match with a non-live builder and writes it as `pending` (recovered or
    /// orphan `held` records, LOST with an unusable builder). No second workout: the write is
    /// skipped when one with this `FutbolMatchId` exists. False keeps the record `held`.
    func saveRecorded(_ rm: RecordedMatch) async -> Bool {
        let id = MatchIds.string(rm.id)
        guard let exists = await backend.workoutExists(matchId: id) else {
            log.e(Self.tag, "workout query failed; record kept")
            return false
        }
        if !exists {
            let r = rm.record
            let ok = await backend.saveRecovered(
                r, segments: HealthMapping.segments(r), laps: HealthMapping.lapEpochs(r),
                metadata: HealthMapping.workoutMetadata(HealthMapping.facts(from: r), matchId: id, endReason: r.endReason)
            )
            if !ok {
                log.e(Self.tag, "recovered workout not saved; record kept")
                return false
            }
        } else {
            log.i(Self.tag, "workout already saved for this Match")
        }
        // The current record replaces a `held` copy (a Resume after recovery adds play to it);
        // `write` is a no-op for `sent` or `rejected`, and an orphan's bytes are its own.
        return outbox?.write(id, rm.data, .pending) ?? true
    }

    // MARK: - Helpers

    private func backendEvent(_ e: BackendEvent) {
        MainThread.check()
        if ownEnd || !live || lost { return }
        switch e {
        case .failed(let msg): log.w(Self.tag, "workout failed: \(msg)")
        case .ended: log.w(Self.tag, "workout ended by the system")
        }
        lost = true
        onLost?()
    }

    private func finished() {
        if live { backend.close() }
        reset()
        metrics?.matchEnded()
    }

    private func reset() {
        live = false
        startedAtMs = nil
        lost = false
        ownEnd = false
        facts = nil
        done = []
        finalizeOk = false
    }
}
