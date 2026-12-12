import FutbolCore
import XCTest
@testable import FutbolWatch

/// Counts recorder calls as the vector runners do (`final.recorder`).
final class CountingRecorder: RecorderPort {
    var calls: [String] = []
    var facts: MatchFacts?
    func create(_ spec: FieldSpec) -> Bool { calls.append("create"); return true }
    func start() { calls.append("start") }
    func stop() { calls.append("stop") }
    func addLap() { calls.append("addLap") }
    func updateFacts(_ facts: MatchFacts) { self.facts = facts }
    func save() -> Bool { calls.append("save"); return true }
    func discard() -> Bool { calls.append("discard"); return true }
    func isRecording() -> Bool { true }
}

@MainActor
final class DemoScriptTests: XCTestCase {
    private func resources() throws -> DemoMode.Resources {
        DemoMode.Resources(
            tour: try TestShared.data("vectors/tour.json"),
            hrCsv: String(decoding: try TestShared.data("fixtures/hr/match-hr.csv"), as: UTF8.self),
            gpx: String(decoding: try TestShared.data("fixtures/routes/pitch-loop.gpx"), as: UTF8.self)
        )
    }

    func testTheTourScriptReachesTheVectorsFinalState() throws {
        let script = try XCTUnwrap(DemoScript.parse(try TestShared.data("vectors/tour.json")))
        XCTAssertEqual(script.store["halfLen"], .int(2))
        XCTAssertEqual(script.store["scoreOn"], .bool(true))
        let store = MemoryStore()
        store.values = script.store
        let settings = SettingsModel(store)
        settings.load()
        let time = FakeTime(now: 0)
        let metrics = FakeMetrics()
        let rec = CountingRecorder()
        let c = MatchController(
            recorder: rec, metrics: metrics, gps: FakeGps(), alerts: FakeAlerts(), time: time, settings: settings,
            journal: MemoryJournal(), logger: LogLines().logger()
        )
        for step in script.steps {
            time.now = step.t
            DemoScript.applyMetrics(step.metrics, to: &metrics.m)
            if !DemoScript.perform(step, c) { XCTAssertTrue(c.onSaveChosen()) }
        }
        XCTAssertEqual(c.getState(), .preMatch)
        XCTAssertEqual(rec.calls, ["create", "start", "addLap", "addLap", "addLap", "stop", "save"])
        XCTAssertEqual(rec.facts?.home, 2)
        XCTAssertEqual(rec.facts?.away, 1)
    }

    func testFixtureParsers() throws {
        let r = try resources()
        let hr = DemoMetrics.parseHr(r.hrCsv)
        XCTAssertEqual(hr.count, 7201)
        XCTAssertEqual(hr.first, 66)
        let route = DemoMetrics.parseGpx(r.gpx)
        XCTAssertEqual(route.count, 901)
        XCTAssertEqual(route[0].lat, 9.9998784, accuracy: 1e-9)
        XCTAssertGreaterThan(DemoMetrics.metres((0, 0), (0, 0.001)), 100)
    }

    func testTheScriptedDemoPlaysTheTourInUnderTwoMinutes() async throws {
        let dir = TempDir()
        defer { dir.remove() }
        let scheduler = ManualScheduler()
        let made = try XCTUnwrap(DemoMode.makeHost(
            arguments: ["-FutbolDemo"], resources: try resources(), dir: dir.url, alerts: FakeAlerts(),
            scheduler: scheduler, ticker: ManualTicker(), units: .metric, log: LogLines().logger()
        ))
        let host = made.host
        host.launch()
        for _ in 0..<20 { await Task.yield() }
        let driver = try XCTUnwrap(made.driver)
        driver.start()
        var realMs: Int64 = 0
        var states: Set<MatchState.Id> = []
        while !scheduler.pending.isEmpty {
            realMs += scheduler.pending.map(\.0).max() ?? 0
            scheduler.runAll()
            states.insert(host.view.state)
            await host.saveTask?.value
        }
        XCTAssertLessThan(realMs, 120_000)
        XCTAssertEqual(host.view.state, .preMatch)
        XCTAssertTrue(states.isSuperset(of: [.playing, .paused, .halftime, .fullTime, .shootout, .summary, .saveMenu]))
        XCTAssertEqual(host.events.last?.event, OverlayEvents.saveResult(true))
        XCTAssertEqual(host.env.outbox?.unsyncedCount(), 1)
    }

    func testManualDemoJumpsToTheEndOfThePeriodOnThePrimaryAction() async throws {
        let dir = TempDir()
        defer { dir.remove() }
        let made = try XCTUnwrap(DemoMode.makeHost(
            arguments: ["-FutbolDemoManual", "-FutbolDemoReset"], resources: try resources(), dir: dir.url,
            alerts: FakeAlerts(), scheduler: ManualScheduler(), ticker: ManualTicker(), units: .metric,
            log: LogLines().logger()
        ))
        XCTAssertNil(made.driver)
        let host = made.host
        host.launch()
        host.primaryAction()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .playing)
        host.primaryAction()
        XCTAssertTrue(host.view.endHalfDue)
        XCTAssertEqual(host.overlays, [.halfPrompt])
        XCTAssertNotNil(host.view.dataPage?.primary.distanceText)
    }

    func testAManualDemoRelaunchRecoversWithoutASession() async throws {
        let dir = TempDir()
        defer { dir.remove() }
        func make(_ args: [String]) throws -> MatchHost {
            try XCTUnwrap(DemoMode.makeHost(
                arguments: args, resources: try resources(), dir: dir.url, alerts: FakeAlerts(),
                scheduler: ManualScheduler(), ticker: ManualTicker(), units: .metric, log: LogLines().logger()
            )).host
        }
        let first = try make(["-FutbolDemoManual", "-FutbolDemoReset"])
        first.launch()
        first.primaryAction()
        await first.startTask?.value
        XCTAssertEqual(first.view.state, .playing)
        let second = try make(["-FutbolDemoManual"])
        second.launch()
        XCTAssertEqual(second.recoveryOutcome, .ended)
        XCTAssertEqual(second.view.state, .summary)
        XCTAssertEqual(second.controller.endReason(), .stopped)
        XCTAssertEqual(second.events.last?.event, .toast(textId: "MatchRecovered", kind: .info))
    }
}
