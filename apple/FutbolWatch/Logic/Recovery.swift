import Foundation
import FutbolCore

/// Recovery of a journaled Match at launch (design "Match_Journal and recovery", task 8.7;
/// the Wear `RecoveryCoordinator` order):
///
/// 1. `readAll()` nil, or a first entry that is not the kickoff: E, journal cleared, PreMatch.
/// 2. A Match in progress: wait for `WorkoutBackend.recoverActiveSession` (the call, or the
///    session `AppDelegate.handleActiveWorkoutRecovery` hands over) for at most 5 s; the
///    path is chosen only then. Meanwhile `MatchHost` shows no interactive screen. A session
///    that arrives after the no-session path was chosen is ended and discarded (W).
/// 3. `startedAtMs` of `HKRecorder` and `HKMetrics` is the kickoff entry's `t` on both paths.
/// 4. Session: adopt it, `restore(entries, now)`, "Match recovered".
///    No session: `restore`, `endRecovered(clearJournal: false)`, the Match_Record into the
///    Outbox as `held` under `MatchIds.fromKickoff`, then the journal is cleared, so a kill in
///    between replays the same journal and rewrites the same file. Save saves it with a
///    non-live builder and promotes it to `pending`; Discard deletes it.
/// 5. No Match in progress (empty or discarded journal): a recovered session no Match owns is
///    ended, and each orphan `held` record is saved to HealthKit and promoted to `pending`; on
///    failure it stays `held` (E) for the next launch (phase 8 progress file, decision 8).
@MainActor
final class Recovery {
    static let tag = "Recovery"
    static let timeoutMs: Int64 = 5000

    enum Outcome: Equatable, Sendable {
        /// No Match in the journal (orphans handled).
        case nothing
        /// The journal could not be used and was cleared (orphans handled).
        case discarded
        /// The running session was adopted.
        case adopted
        /// No session: the Match is in Summary and in the Outbox as `held`.
        case ended
    }

    private let journal: JournalPort
    private let backend: WorkoutBackend
    private let recorder: HKRecorder
    private let outbox: Outbox?
    private let time: TimeSource
    private let scheduler: Scheduling
    private let log: Logger

    init(
        journal: JournalPort, backend: WorkoutBackend, recorder: HKRecorder, outbox: Outbox?, time: TimeSource,
        scheduler: Scheduling, log: Logger
    ) {
        self.journal = journal
        self.backend = backend
        self.recorder = recorder
        self.outbox = outbox
        self.time = time
        self.scheduler = scheduler
        self.log = log
    }

    /// Runs recovery for `controller` (fresh, in PreMatch). `waiting(true)` while the session
    /// is awaited; `record` builds the Match_Record from the restored controller; `done` gets
    /// the outcome (after the orphan saves when no Match was in progress).
    func run(
        controller: MatchController, record: @escaping () -> RecordedMatch?,
        waiting: @escaping (Bool) -> Void, done: @escaping (Outcome) -> Void
    ) {
        MainThread.check()
        guard let entries = journal.readAll() else {
            discard("journal unreadable, discarded")
            handleOrphans { done(.discarded) }
            return
        }
        if entries.isEmpty {
            handleOrphans { done(.nothing) }
            return
        }
        guard let first = entries.first, first.op == "button", first.settings != nil, first.epochMs != nil else {
            discard("journal does not start with the kickoff, discarded")
            handleOrphans { done(.discarded) }
            return
        }
        waiting(true)
        let run = Pending(entries: entries, controller: controller, record: record, waiting: waiting, done: done)
        pending = run
        backend.recoverActiveSession { [weak self] adopted in
            self?.sessionAnswer(adopted, run)
        }
        if pending !== run { return }
        scheduler.after(Self.timeoutMs) { [weak self] in
            self?.timedOut(run)
        }
    }

    /// The wait for the session of one run.
    private final class Pending {
        let entries: [JournalEntry]
        let controller: MatchController
        let record: () -> RecordedMatch?
        let waiting: (Bool) -> Void
        let done: (Outcome) -> Void
        init(
            entries: [JournalEntry], controller: MatchController, record: @escaping () -> RecordedMatch?,
            waiting: @escaping (Bool) -> Void, done: @escaping (Outcome) -> Void
        ) {
            self.entries = entries
            self.controller = controller
            self.record = record
            self.waiting = waiting
            self.done = done
        }
    }

    private var pending: Pending?

    private func sessionAnswer(_ adopted: Bool, _ run: Pending) {
        guard pending === run else {
            if adopted {
                log.w(Self.tag, "late session ended and discarded")
                backend.discardLateSession()
            }
            return
        }
        resolve(run, adopted: adopted)
    }

    private func timedOut(_ run: Pending) {
        guard pending === run else { return }
        log.w(Self.tag, "no workout session within 5 s, treated as none")
        resolve(run, adopted: false)
    }

    private func resolve(_ run: Pending, adopted: Bool) {
        pending = nil
        run.waiting(false)
        run.done(proceed(run.entries, adopted: adopted, controller: run.controller, record: run.record))
    }

    private func proceed(
        _ entries: [JournalEntry], adopted: Bool, controller: MatchController, record: () -> RecordedMatch?
    ) -> Outcome {
        let startedAt = entries[0].t
        if adopted {
            recorder.adopt(startedAtMs: startedAt)
        } else {
            recorder.recoveredWithoutSession(startedAtMs: startedAt)
        }
        guard controller.getState() == .preMatch, controller.restore(entries, now: time.nowMs()) else {
            _ = recorder.discard()
            if adopted { backend.discardLateSession() }
            discard("journal could not be replayed, discarded")
            return .discarded
        }
        if adopted {
            log.i(Self.tag, "recovered \(entries.count) entries with the running session")
            return .adopted
        }
        controller.endRecovered(clearJournal: false)
        if let rm = record(), outbox?.write(MatchIds.string(rm.id), rm.data, .held) ?? false {
            journal.clear()
        } else {
            // Journal kept: the next launch rebuilds the Match; Save or Discard clears it.
            log.w(Self.tag, "recovered Match: held copy not written, journal kept")
        }
        log.i(Self.tag, "recovered \(entries.count) entries without a session: \(controller.endReason()?.garminName ?? "?")")
        return .ended
    }

    /// No Match in progress: end a session no Match owns, then save each orphan `held` record.
    private func handleOrphans(_ then: @escaping () -> Void) {
        backend.discardLateSession()
        guard let outbox else {
            then()
            return
        }
        let held = outbox.held()
        if held.isEmpty {
            then()
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for id in held {
                guard let data = outbox.read(id), case .ok(let r) = MatchRecordCodec.decode(data), let uuid = UUID(uuidString: id) else {
                    self.log.e(Self.tag, "orphan held record unreadable, kept")
                    continue
                }
                if await self.recorder.saveRecorded(RecordedMatch(id: uuid, record: r, data: data)) {
                    self.log.w(Self.tag, "orphan held record saved to Health and promoted to pending")
                } else {
                    self.log.e(Self.tag, "orphan held record not saved, kept held for the next launch")
                }
            }
            then()
        }
    }

    private func discard(_ msg: String) {
        log.e(Self.tag, msg)
        journal.clear()
    }
}
