import FutbolCore
import XCTest
@testable import FutbolWatch
/// Task 10.4, parity G3 (Requirement 16.2, demo-mode part): `-FutbolDemoLong` sets up the long
/// Match and `DemoFastClock` plays it through the demo host (real `MatchHost`, `HKRecorder` over
/// `DemoBackend`, journal, sample log and Outbox), one Core tick per demo second. The same Match
/// runs on the watch simulator in `LongDemoMatchUITests`; this is the Linux check of the clock.
@MainActor
final class DemoLongMatchTests: XCTestCase {
    private func resources() throws -> DemoMode.Resources {
        DemoMode.Resources(
            tour: try TestShared.data("vectors/tour.json"),
            hrCsv: String(decoding: try TestShared.data("fixtures/hr/match-hr.csv"), as: UTF8.self),
            gpx: String(decoding: try TestShared.data("fixtures/routes/pitch-loop.gpx"), as: UTF8.self)
        )
    }
    /// Runs the fast clock's scheduled steps until it lets no more time pass; returns the steps.
    private func runClock(_ s: ManualScheduler, _ c: MatchController) -> Int {
        var steps = 0
        repeat {
            s.runAll()
            steps += 1
        } while DemoFastClock.wantsTime(c) && steps < 1000
        s.runAll() // the step that finds nothing to do
        return steps
    }
    func testLongDemoPlaysTwoBy45PlusEtAndAThirtyKickShootout() async throws {
        let dir = TempDir()
        defer { dir.remove() }
        let s = ManualScheduler()
        let made = try XCTUnwrap(DemoMode.makeHost(
            arguments: ["-FutbolDemoManual", "-FutbolDemoReset", "-FutbolDemoLong"], resources: try resources(),
            dir: dir.url, alerts: FakeAlerts(), scheduler: s, ticker: ManualTicker(), units: .metric,
            log: LogLines().logger()
        ))
        let host = made.host
        let c = host.controller
        host.launch()
        XCTAssertEqual(host.settings.halfLength(), 45)
        XCTAssertEqual(host.settings.etLength(), 15)
        XCTAssertTrue(host.settings.knockout())
        // PreMatch: no time passes.
        XCTAssertFalse(DemoFastClock.wantsTime(c))
        host.primaryAction()
        await host.startTask?.value
        XCTAssertEqual(c.getState(), .playing)
        var realMs: Int64 = 0
        func play(_ name: String, minutes: Int) {
            let steps = runClock(s, c)
            realMs += Int64(steps) * DemoFastClock.stepMs
            XCTAssertEqual(c.getState(), .playing, name)
            XCTAssertTrue(c.endHalfDue(), name)
            // The demo clock is real time plus the jumps, so a few real milliseconds may add.
            let limit = Int64(minutes) * 60_000 + DemoFastClock.stoppageMs
            XCTAssertTrue((limit..<limit + 2000).contains(c.clockMs()), "\(name): clock \(c.clockMs())")
            // The Primary_Action opens the half prompt; the manual demo's jump adds nothing.
            host.primaryAction()
            XCTAssertEqual(host.overlays, [.halfPrompt], name)
            c.onEndHalfConfirmed()
        }
        func pause(_ name: String, minutes: Int64) {
            realMs += Int64(runClock(s, c)) * DemoFastClock.stepMs
            XCTAssertEqual(c.getState(), .halftime, name)
            XCTAssertTrue((minutes * 60_000..<minutes * 60_000 + 2000).contains(c.halftimeMs()), "\(name): \(c.halftimeMs())")
            XCTAssertFalse(DemoFastClock.wantsTime(c), name)
            c.onButton()
        }
        play("1st half", minutes: 45)
        pause("halftime", minutes: 15)
        play("2nd half", minutes: 45)
        XCTAssertEqual(c.getState(), .fullTime)
        c.onExtraTimeChosen()
        pause("ET break", minutes: 5)
        play("ET 1st half", minutes: 15)
        pause("ET halftime", minutes: 5)
        play("ET 2nd half", minutes: 15)
        XCTAssertEqual(c.getState(), .fullTime)
        c.onPenaltiesChosen()
        for k in 0..<30 {
            let home = k % 2 == 0
            c.onKick(home, home || k != 29)
        }
        XCTAssertEqual(c.shootout()?.size(), 30)
        s.runAll()
        XCTAssertFalse(DemoFastClock.wantsTime(c), "no time passes in the Shootout")
        c.onEndShootoutConfirmed()
        c.onSummaryDone()
        XCTAssertEqual(c.getState(), .saveMenu)
        XCTAssertEqual(c.periodStats().count, 4)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(c.getState(), .preMatch)
        XCTAssertEqual(host.events.last?.event, OverlayEvents.saveResult(true))
        XCTAssertEqual(host.env.outbox?.unsyncedCount(), 1)
        // About 2 h 25 min of Match time at 1,200 times real time.
        XCTAssertLessThan(realMs, 20_000)
    }
}
