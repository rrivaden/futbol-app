import FutbolCore
import XCTest
@testable import FutbolWatch

/// One app process over shared durable state (journal, store, files, clock).
@MainActor
final class Process {
    let backend = FakeBackend()
    let scheduler = ManualScheduler()
    let lines: LogLines
    let host: MatchHost
    let recorder: HKRecorder
    let metrics: HKMetrics
    var outcome: Recovery.Outcome?

    init(_ d: Durable, recovery: Bool = true) {
        lines = d.lines
        let log = d.lines.logger()
        metrics = HKMetrics(time: d.time, log: log)
        let outbox = Outbox(dir: d.dir.file("outbox"), log: log)
        let samples = SampleLog(dir: d.dir.url, log: log, nowMs: { d.time.now })
        recorder = HKRecorder(backend: backend, time: d.time, metrics: metrics, outbox: outbox, log: log)
        var env = WatchEnvironment(
            time: d.time, metrics: metrics, recorder: recorder, gps: FakeGps(), alerts: FakeAlerts(),
            store: d.store, journal: d.journal, log: log, startGate: FakeGate(), ticker: ManualTicker()
        )
        env.outbox = outbox
        env.samples = samples
        if recovery {
            env.recovery = Recovery(
                journal: d.journal, backend: backend, recorder: recorder, outbox: outbox, time: d.time,
                scheduler: scheduler, log: log
            )
        }
        host = MatchHost(env: env)
    }

    var outbox: Outbox { host.env.outbox! }
}

@MainActor
final class Durable {
    let time = FakeTime()
    let store = MemoryStore()
    let journal = MemoryJournal()
    let lines = LogLines()
    let dir = TempDir()
}

@MainActor
final class RecoveryTests: XCTestCase {
    /// A live Match: kickoff, 30 s, a goal, 10 s; the process then dies.
    private func liveMatch(_ d: Durable, extra: (MatchHost) -> Void = { _ in }) async -> Int64 {
        let p = Process(d, recovery: false)
        p.host.pressStart()
        await p.host.startTask?.value
        let kickoffT = d.time.now
        d.time.advance(30_000)
        p.host.tick()
        p.host.controller.onGoal(true)
        d.time.advance(10_000)
        p.host.tick()
        extra(p.host)
        return kickoffT
    }

    private func relaunch(_ d: Durable) -> Process {
        let p = Process(d)
        p.host.launch()
        return p
    }

    func testUnreadableJournalIsDiscarded() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        d.journal.unreadable = true
        let p = relaunch(d)
        await settle()
        XCTAssertEqual(p.host.recoveryOutcome, .discarded)
        XCTAssertEqual(p.host.view.state, .preMatch)
        XCTAssertEqual(d.journal.clears, 2, "kickoff clear, then the discard")
        XCTAssertEqual(d.lines.with("E/Recovery").count, 1)
    }

    func testSessionPathRestoresTheMatchWithTheSession() async {
        let d = Durable()
        defer { d.dir.remove() }
        let kickoffT = await liveMatch(d)
        d.time.advance(5_000)
        let p = relaunch(d)
        XCTAssertTrue(p.host.recovering, "no interactive screen while waiting")
        p.host.primaryAction()
        XCTAssertEqual(p.host.view.state, .preMatch)
        p.backend.deliverSession(true)
        XCTAssertFalse(p.host.recovering)
        XCTAssertEqual(p.host.recoveryOutcome, .adopted)
        XCTAssertEqual(p.host.view.state, .playing)
        XCTAssertEqual(p.host.controller.homeScore(), 1)
        XCTAssertEqual(p.host.controller.clockMs(), 45_000)
        XCTAssertTrue(p.recorder.live)
        XCTAssertEqual(p.recorder.startedAtMs, kickoffT)
        XCTAssertEqual(p.metrics.read().elapsedTimeMs, 45_000)
        XCTAssertEqual(p.host.events.last?.event, .toast(textId: "MatchRecovered", kind: .info))
        XCTAssertFalse(d.journal.entries.isEmpty, "journal kept for the running Match")
        p.scheduler.runAll()
        XCTAssertEqual(p.host.recoveryOutcome, .adopted, "the timeout after the answer does nothing")
    }

    func testASessionTwoSecondsAfterLaunchTakesTheSessionPath() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p = relaunch(d)
        XCTAssertEqual(p.scheduler.pending.map(\.0), [5000])
        d.time.advance(2_000)
        XCTAssertNil(p.host.recoveryOutcome)
        p.backend.deliverSession(true)
        XCTAssertEqual(p.host.recoveryOutcome, .adopted)
    }

    func testNoSessionWithinFiveSecondsTakesTheNoSessionPath() async throws {
        let d = Durable()
        defer { d.dir.remove() }
        let kickoffT = await liveMatch(d)
        let p = relaunch(d)
        p.scheduler.runAll()
        XCTAssertEqual(p.host.recoveryOutcome, .ended)
        XCTAssertEqual(p.host.view.state, .summary)
        XCTAssertEqual(p.host.controller.endReason(), .stopped)
        XCTAssertEqual(p.recorder.startedAtMs, kickoffT)
        XCTAssertFalse(p.recorder.live)
        XCTAssertEqual(d.journal.entries, [], "journal cleared after the held write")
        let held = p.outbox.held()
        XCTAssertEqual(held.count, 1)
        let epoch = try XCTUnwrap(p.host.controller.kickoffEpochMs())
        XCTAssertEqual(held, [MatchIds.string(MatchIds.fromKickoff(epoch))])
        XCTAssertEqual(d.lines.with("W/Recovery").count, 1)
        // A session after the choice is ended and discarded.
        p.backend.deliverSession(true)
        XCTAssertTrue(p.backend.calls.contains("discardLateSession"))
        XCTAssertEqual(d.lines.with("W/Recovery").count, 2)
        XCTAssertEqual(p.host.view.state, .summary)
    }

    func testNoSessionAnswerSavesWithANonLiveBuilderAndPromotes() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p = relaunch(d)
        p.backend.deliverSession(false)
        XCTAssertEqual(p.host.recoveryOutcome, .ended)
        p.host.controller.onSummaryDone()
        p.host.chooseSave()
        await p.host.saveTask?.value
        XCTAssertEqual(p.host.view.state, .preMatch)
        XCTAssertEqual(p.backend.saved.count, 1)
        XCTAssertEqual(p.backend.saved[0].record.endReason, "STOPPED")
        XCTAssertEqual(p.backend.saved[0].metadata[HealthMapping.homeScore], .int(1))
        XCTAssertEqual(p.outbox.held(), [])
        XCTAssertEqual(p.host.view.preMatch?.unsyncedCount, 1)
    }

    func testResumeAfterANoSessionRecoverySavesTheCurrentRecordToTheOutbox() async throws {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p = relaunch(d)
        p.backend.deliverSession(false)
        let id = try XCTUnwrap(p.outbox.held().first)
        let heldBytes = p.outbox.read(id)
        p.host.controller.onSummaryDone()
        p.host.menuItem(MenuModel.Item(.resume, "Resume"))
        XCTAssertEqual(p.host.view.state, .playing)
        d.time.advance(20_000)
        p.host.tick()
        p.host.controller.onGoal(true)
        d.time.advance(5_000)
        p.host.tick()
        p.host.controller.onButton()
        p.host.controller.onStopTapped()
        p.host.controller.onButton()
        XCTAssertEqual(p.host.view.state, .saveMenu)
        p.host.chooseSave()
        await p.host.saveTask?.value
        XCTAssertEqual(p.host.view.state, .preMatch)
        XCTAssertEqual(p.backend.saved.count, 1)
        XCTAssertEqual(p.backend.saved[0].metadata[HealthMapping.homeScore], .int(2))
        XCTAssertEqual(p.outbox.state(id), .pending)
        XCTAssertEqual(p.outbox.read(id), MatchRecordCodec.encode(p.backend.saved[0].record))
        XCTAssertNotEqual(p.outbox.read(id), heldBytes, "the resumed play replaced the held copy")
    }
    func testNoSessionDiscardDeletesTheHeldRecord() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p = relaunch(d)
        p.backend.deliverSession(false)
        p.host.controller.onSummaryDone()
        p.host.menuItem(MenuModel.Item(.discard, "Discard"))
        p.host.confirm(.discard)
        XCTAssertEqual(p.host.view.state, .preMatch)
        XCTAssertTrue(p.outbox.isEmpty)
    }

    func testNoSessionAfterARecorderLossIsLost() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d) { host in host.controller.onRecorderLost() }
        let p = relaunch(d)
        p.backend.deliverSession(false)
        XCTAssertEqual(p.host.view.state, .summary)
        XCTAssertEqual(p.host.controller.endReason(), .lost)
    }

    func testAKillBetweenTheHeldWriteAndTheClearGivesTheSameIdAndOneFile() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let saved = d.journal.entries
        let p1 = relaunch(d)
        p1.backend.deliverSession(false)
        let id1 = p1.outbox.held()
        // The process died before the clear: the journal is still there.
        d.journal.entries = saved
        let p2 = relaunch(d)
        p2.backend.deliverSession(false)
        XCTAssertEqual(p2.outbox.held(), id1)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: d.dir.file("outbox").path)) ?? []
        XCTAssertEqual(files.filter { $0.hasSuffix(".json") }.count, 1)
    }

    func testAnOrphanHeldRecordIsSavedAndPromoted() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p1 = relaunch(d)
        p1.backend.deliverSession(false)
        XCTAssertEqual(p1.outbox.held().count, 1)
        // Killed in Summary; the next launch has no journal.
        let p2 = relaunch(d)
        await settle()
        XCTAssertEqual(p2.host.recoveryOutcome, .nothing)
        XCTAssertEqual(p2.backend.saved.count, 1)
        XCTAssertEqual(p2.outbox.held(), [])
        XCTAssertEqual(p2.outbox.unsyncedCount(), 1)
        XCTAssertEqual(p2.host.view.preMatch?.unsyncedCount, 1)
        XCTAssertTrue(p2.backend.calls.contains("discardLateSession"), "a session no Match owns is ended")
    }

    func testAnOrphanThatCannotBeSavedStaysHeld() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p1 = relaunch(d)
        p1.backend.deliverSession(false)
        let p2 = Process(d)
        p2.backend.saveRecoveredOk = false
        p2.host.launch()
        await settle()
        XCTAssertEqual(p2.outbox.held().count, 1)
        XCTAssertEqual(d.lines.with("E/Recovery").count, 1)
    }

    func testAnOrphanWithAnExistingWorkoutIsNotWrittenTwice() async {
        let d = Durable()
        defer { d.dir.remove() }
        _ = await liveMatch(d)
        let p1 = relaunch(d)
        p1.backend.deliverSession(false)
        let id = p1.outbox.held()[0]
        let p2 = Process(d)
        p2.backend.existing = [id]
        p2.host.launch()
        await settle()
        XCTAssertEqual(p2.backend.saved.count, 0)
        XCTAssertEqual(p2.outbox.state(id), .pending)
    }

    private func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }
}
