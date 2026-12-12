import FutbolCore
import XCTest
@testable import FutbolWatch

@MainActor
final class FakeAuth: HealthAuthorizing {
    var status: HealthAuthStatus = .notDetermined
    var requests = 0
    func workoutStatus() -> HealthAuthStatus { status }
    func requestAuthorization() { requests += 1 }
}

@MainActor
final class StartGateTests: XCTestCase {
    func testEachAuthorizationStatus() async {
        let auth = FakeAuth()
        let gate = StartGate(auth: auth)
        for s in HealthAuthStatus.allCases {
            auth.status = s
            let block = await gate.check()
            XCTAssertEqual(block, s == .sharingAuthorized ? nil : .healthAccess, "\(s)")
        }
        gate.requestAccess()
        XCTAssertEqual(auth.requests, 1)
    }

    func testTheHealthAccessToastTapRequestsAuthorization() {
        let rig = HostRig()
        let host = rig.host()
        host.toastTapped(.toast(textId: "HealthAccessNeeded", kind: .error))
        host.toastTapped(.toast(textId: "CantStart", kind: .error))
        XCTAssertEqual(rig.gate.accessRequests, 1)
    }

    func testSettingsOpenedWhileTheGateRunsGivesNoKickoff() async {
        let rig = HostRig()
        rig.gate.hold = true
        let host = rig.host()
        host.primaryAction()
        await rig.settle()
        XCTAssertTrue(rig.gate.isWaiting)
        host.hold()
        XCTAssertEqual(host.overlays, [.settings])
        rig.gate.resume(nil)
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(rig.recorder.calls, [])
    }
}

/// A controller wired to an `HKRecorder` over a `FakeBackend`, as `MatchHost` wires them.
@MainActor
final class RecorderRig {
    let time = FakeTime()
    let backend = FakeBackend()
    let lines = LogLines()
    let dir = TempDir()
    lazy var outbox = Outbox(dir: dir.url, log: lines.logger())
    lazy var metrics = HKMetrics(time: time, log: lines.logger())
    lazy var recorder = HKRecorder(backend: backend, time: time, metrics: metrics, outbox: outbox, log: lines.logger())
    let store = MemoryStore()
    let journal = MemoryJournal()
    let gate = FakeGate()
    let ticker = ManualTicker()

    func host() -> MatchHost {
        var env = WatchEnvironment(
            time: time, metrics: metrics, recorder: recorder, gps: FakeGps(), alerts: FakeAlerts(),
            store: store, journal: journal, log: lines.logger(), startGate: gate, ticker: ticker
        )
        env.outbox = outbox
        return MatchHost(env: env)
    }

    func kickoff(_ host: MatchHost) async {
        host.pressStart()
        await host.startTask?.value
    }

    /// Kickoff, 1 min, Stop, Summary done: the Save menu.
    func toSaveMenu(_ host: MatchHost) async {
        await kickoff(host)
        time.advance(60_000)
        host.tick()
        host.controller.onButton()
        host.controller.onStopTapped()
        host.controller.onButton()
    }
}

@MainActor
final class HKRecorderTests: XCTestCase {
    func testCallOrderAndPauseThroughSummary() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.kickoff(host)
        XCTAssertEqual(r.backend.calls, ["createSession", "begin"])
        XCTAssertEqual(r.recorder.startedAtMs, r.time.now)
        XCTAssertEqual(r.metrics.startedAtMs, r.time.now)
        host.controller.onButton()
        host.controller.onStopTapped()
        XCTAssertEqual(r.backend.calls.last, "pause", "Summary pauses the session")
        host.controller.onButton()
        host.controller.onResumeChosen()
        XCTAssertEqual(r.backend.calls.last, "resume")
        XCTAssertFalse(r.backend.calls.contains("end"), "never ended before Save or Discard")
    }

    func testLapAtEachLaterKickoff() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        r.store.values[SettingsModel.keyHalfLen] = .int(1)
        let host = r.host()
        await r.kickoff(host)
        r.time.advance(60_000)
        host.tick()
        host.controller.onEndHalfConfirmed()
        host.controller.onButton()
        XCTAssertEqual(r.backend.calls.filter { $0 == "addLap" }.count, 1)
    }

    func testSaveRunsEveryStepThenTheRecordIsPending() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.toSaveMenu(host)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(host.events.last?.event, OverlayEvents.saveResult(true))
        XCTAssertEqual(
            Array(r.backend.calls.suffix(7)),
            ["addSegments", "addMetadata", "end", "endCollection", "finishWorkout", "finishRoute", "close"]
        )
        XCTAssertEqual(r.backend.segments.count, 1)
        XCTAssertEqual(r.backend.metadata[HealthMapping.endReason], .text("STOPPED"))
        let ids = r.outbox.toSend()
        XCTAssertEqual(ids.count, 1)
        XCTAssertEqual(r.backend.metadata[HealthMapping.matchId], .text(ids[0]))
        XCTAssertEqual(host.view.preMatch?.unsyncedCount, 1)
        XCTAssertNil(r.metrics.startedAtMs)
    }

    func testAFailedStepStaysInTheSaveMenuAndARetryContinues() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.toSaveMenu(host)
        r.backend.failOnce = ["finishWorkout"]
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .saveMenu)
        XCTAssertEqual(host.events.last?.event, OverlayEvents.saveResult(false))
        XCTAssertEqual(r.outbox.toSend(), [])
        let before = r.backend.calls.count
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(Array(r.backend.calls[before...]), ["finishWorkout", "finishRoute", "close"])
        XCTAssertEqual(r.outbox.toSend().count, 1)
    }

    func testDiscardAndFinalizeEndsAreNotLosses() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.toSaveMenu(host)
        XCTAssertTrue(host.controller.onDiscardConfirmed())
        r.backend.onEvent?(.ended)
        XCTAssertEqual(host.controller.lostCount(), 0)
        XCTAssertEqual(r.backend.calls.suffix(2), ["discard", "close"])
        await r.toSaveMenu(host)
        host.chooseSave()
        await host.saveTask?.value
        r.backend.onEvent?(.ended)
        XCTAssertEqual(host.controller.lostCount(), 0)
    }

    func testAnUnexpectedEndIsLostAndTheRecordIsHeld() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.kickoff(host)
        r.time.advance(30_000)
        host.tick()
        r.backend.onEvent?(.failed("boom"))
        r.backend.onEvent?(.ended)
        XCTAssertEqual(host.controller.getState(), .summary)
        XCTAssertEqual(host.controller.endReason(), .lost)
        XCTAssertEqual(host.controller.lostCount(), 1)
        XCTAssertEqual(r.outbox.held().count, 1)
        XCTAssertEqual(host.view.preMatch, nil)
    }

    func testLostSaveFallsBackToANonLiveBuilder() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.kickoff(host)
        r.time.advance(30_000)
        host.tick()
        r.backend.builderUsable = false
        r.backend.onEvent?(.failed("gone"))
        host.controller.onButton()
        XCTAssertEqual(host.controller.getState(), .saveMenu)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(r.backend.saved.count, 1)
        XCTAssertEqual(r.backend.saved[0].metadata[HealthMapping.endReason], .text("LOST"))
        XCTAssertFalse(r.backend.calls.contains("addSegments"))
        XCTAssertEqual(r.outbox.held(), [])
        XCTAssertEqual(r.outbox.toSend().count, 1, "held promoted to pending")
    }

    func testLostSaveWithAUsableBuilderFinishesIt() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let host = r.host()
        await r.kickoff(host)
        r.backend.onEvent?(.ended)
        host.controller.onButton()
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertTrue(r.backend.calls.contains("finishWorkout"))
        XCTAssertEqual(r.backend.saved.count, 0)
        XCTAssertEqual(r.outbox.toSend().count, 1)
    }

    func testCreateFailureIsCantStart() async {
        let r = RecorderRig()
        defer { r.dir.remove() }
        r.backend.createOk = false
        let host = r.host()
        await r.kickoff(host)
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertEqual(host.events.last?.event, OverlayEvents.cantStart())
        XCTAssertEqual(r.lines.with("E/HKRecorder").count, 1)
    }

    func testSaveRecordedSkipsAnExistingWorkout() async throws {
        let r = RecorderRig()
        defer { r.dir.remove() }
        let rec = try TestShared.record("valid-regulation.json")
        let rm = RecordedMatch(id: UUID(uuidString: rec.id)!, record: rec, data: MatchRecordCodec.encode(rec))
        XCTAssertTrue(r.outbox.write(rec.id, rm.data, .held))
        r.backend.existing = [rec.id]
        let ok = await r.recorder.saveRecorded(rm)
        XCTAssertTrue(ok)
        XCTAssertEqual(r.backend.saved.count, 0)
        XCTAssertEqual(r.outbox.state(rec.id), .pending)
        r.backend.existsQueryFails = true
        let ok2 = await r.recorder.saveRecorded(rm)
        XCTAssertFalse(ok2, "a failed query keeps the record for the next try")
    }
}

final class HealthMappingTests: XCTestCase {
    func testSegmentsLapsAndMetadataFromTheKnockoutFixture() throws {
        let r = try TestShared.record("valid-knockout-et-shootout.json")
        let segs = HealthMapping.segments(r)
        XCTAssertEqual(segs.count, 4)
        XCTAssertEqual(segs[0].startEpochMs, 1_741_446_000_000)
        XCTAssertEqual(segs[0].endEpochMs, 1_741_448_820_000)
        XCTAssertEqual(segs[0].metadata, [
            HealthMapping.period: .int(1), HealthMapping.stoppageSeconds: .int(120),
            HealthMapping.playingSeconds: .int(2640), HealthMapping.sidelineSeconds: .int(180),
        ])
        XCTAssertEqual(segs[3].metadata[HealthMapping.period], .int(4))
        XCTAssertEqual(HealthMapping.lapEpochs(r), [1_741_449_720_000, 1_741_452_900_000, 1_741_453_920_000])
        let f = HealthMapping.facts(from: r)
        let m = HealthMapping.workoutMetadata(f, matchId: r.id, endReason: r.endReason)
        XCTAssertEqual(m, [
            HealthMapping.halfLength: .int(45), HealthMapping.numPeriods: .int(2), HealthMapping.position: .int(2),
            HealthMapping.homeScore: .int(2), HealthMapping.awayScore: .int(2), HealthMapping.etLength: .int(15),
            HealthMapping.penHome: .int(4), HealthMapping.penAway: .int(3),
            HealthMapping.totalPlayingSeconds: .int(7200), HealthMapping.totalSidelineSeconds: .int(420),
            HealthMapping.matchId: .text(r.id), HealthMapping.endReason: .text("ENDED_AT_SHOOTOUT"),
        ])
    }

    func testAbsentKeysWithoutScoreOrKnockout() throws {
        let r = try TestShared.record("valid-score-off.json")
        let m = HealthMapping.workoutMetadata(HealthMapping.facts(from: r), matchId: r.id, endReason: r.endReason)
        for k in [HealthMapping.homeScore, HealthMapping.awayScore, HealthMapping.etLength, HealthMapping.penHome, HealthMapping.penAway] {
            XCTAssertNil(m[k], k)
        }
    }

    func testKnockoutWithoutExtraTimeOrShootoutKeepsTheFitValues() {
        let f = MatchFacts(
            period: 2, stoppageSec: 0, lapPlayingSec: 0, lapSidelineSec: 0, totalPlayingSec: 10, totalSidelineSec: 0,
            halfLen: 45, numPeriods: 2, position: 0, home: 1, away: 0, etLen: 0, penHome: 255, penAway: 255
        )
        let m = HealthMapping.workoutMetadata(f, matchId: "x", endReason: nil)
        XCTAssertEqual(m[HealthMapping.etLength], .int(0))
        XCTAssertEqual(m[HealthMapping.penHome], .int(255))
        XCTAssertNil(m[HealthMapping.endReason])
    }
}
