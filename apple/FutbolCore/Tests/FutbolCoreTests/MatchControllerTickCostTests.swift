import Foundation
import XCTest
@testable import FutbolCore
private typealias Id = MatchState.Id
// Task 10.4, parity gap G3 (Requirement 16.1, first clause): the work of one Core tick does not
// grow with Match length. Mirrors android/core/src/test/kotlin/futbol/core/
// MatchControllerTickCostTest.kt: a long Match (2 x 45 min with stoppage and a Sideline stretch
// per half, Extra time 2 x 15 min, a 30-kick Shootout and Save) runs through the Core on the
// fakes, one tick per simulated second.
//
// Measure. Wall time per tick is a few microseconds and noisy, so a wall-time bound would be
// flaky or prove nothing. The test counts, for every tick, the calls the Core makes through its
// ports: TimeSource reads (every clock, stopwatch and stoppage computation reads the clock, so a
// loop over past Periods or past ticks shows up here), metrics reads, fact updates, recorder
// lifecycle calls, journal appends and log lines. The counts are exact and the same on every
// run. A tick whose cost grew with elapsed time would cost more late in a Period than early in
// it, or more in Extra time than in the first half. The Kotlin test's JVM allocation check has
// no portable Swift counterpart (no per-thread allocation counter on Linux) and is not ported.
final class MatchControllerTickCostTests: XCTestCase {
    /// TimeSource that counts the Core's reads; the fakes keep using the raw FakeTime.
    private final class CountingTime: TimeSource {
        private let t: FakeTime
        var reads = 0
        init(_ t: FakeTime) { self.t = t }
        func nowMs() -> Int64 { reads += 1; return t.nowMs() }
        func epochMs() -> Int64 { reads += 1; return t.epochMs() }
    }
    private let time = FakeTime(1000)
    private lazy var counted = CountingTime(time)
    private lazy var rec = FakeRecorder(time)
    private lazy var met = FakeMetrics(rec)
    private let gps = FakeGps()
    private let alr = FakeAlerts()
    private lazy var settings: SettingsModel = {
        let s = SettingsModel(MemoryStore())
        s.load()
        return s
    }()
    private let journal = FakeJournal()
    private let logger = FakeLogger()
    private lazy var ctl = MatchController(
        recorder: rec, metrics: met, gps: gps, alerts: alr, time: counted, settings: settings,
        journal: journal, logger: logger
    )
    private var cost: [Int] = []
    private var group: [Int] = []
    private var groupNames: [String] = []
    private func ops() -> Int {
        counted.reads + met.readCount + rec.updateFactsCount + rec.calls.count + journal.appendCount + logger.lines.count
    }
    /// `count` ticks of 1 s each, every one's port-call count stored under `name`.
    private func ticks(_ count: Int, _ name: String) {
        let g = groupNames.count
        groupNames.append("\(name) (\(ctl.getState()) p\(ctl.getPeriod()))")
        for _ in 0..<count {
            let n = cost.count
            time.advance(1000)
            met.hr = 60 + n % 60
            met.distanceM = Double(n) * 2.5
            met.speedMps = 2.5
            let before = ops()
            ctl.tick()
            cost.append(ops() - before)
            group.append(g)
        }
    }
    /// One Period: `first` ticks after the first minute, a 2 min Sideline stretch (regulation
    /// only), then the rest up to `totalSec`.
    private func period(_ name: String, _ totalSec: Int, sideline: Bool, first: Int = 600) {
        ticks(60 + first, "\(name) start")
        var left = totalSec - 60 - first
        if sideline {
            ctl.onButton()
            XCTAssertEqual(Id.paused, ctl.getState(), "\(name): Sideline")
            ticks(120, "\(name) sideline")
            ctl.onButton()
            XCTAssertEqual(Id.playing, ctl.getState(), "\(name): back On pitch")
            left -= 120
        }
        ticks(left, "\(name) end")
    }
    func testTickCostDoesNotGrowWithMatchLength() {
        _ = ctl.applyHalfLength(.int(45))
        _ = ctl.applyEtLength(.int(15))
        _ = ctl.applyNumPeriods(.int(2))
        _ = ctl.applyKnockout(.bool(true))
        ticks(30, "pre-match")
        ctl.onButton()
        XCTAssertEqual(Id.playing, ctl.getState(), "kickoff")
        period("1st half", 45 * 60 + 90, sideline: true)
        ctl.onEndHalfConfirmed()
        XCTAssertEqual(Id.halftime, ctl.getState())
        ticks(15 * 60, "halftime")
        ctl.onButton()
        period("2nd half", 45 * 60 + 150, sideline: true)
        ctl.onEndHalfConfirmed()
        XCTAssertEqual(Id.fullTime, ctl.getState())
        ticks(60, "full-time decision")
        ctl.onExtraTimeChosen()
        XCTAssertEqual(Id.halftime, ctl.getState(), "ET break")
        ticks(5 * 60, "ET break")
        ctl.onButton()
        period("ET 1st half", 15 * 60 + 60, sideline: false, first: 300)
        ctl.onEndHalfConfirmed()
        ticks(60, "ET halftime")
        ctl.onButton()
        ticks(300, "ET 2nd half start")
        ticks(600, "ET 2nd half window")
        ticks(60, "ET 2nd half end")
        ctl.onEndHalfConfirmed()
        XCTAssertEqual(Id.fullTime, ctl.getState())
        ticks(30, "full-time decision 2")
        ctl.onPenaltiesChosen()
        XCTAssertEqual(Id.shootout, ctl.getState())
        // 30 kicks, 15 a team, home scores all and away misses the last one: decided at kick 30.
        for k in 0..<30 {
            let home = k % 2 == 0
            ctl.onKick(home, home || k != 29)
            ticks(20, "shootout kicks")
        }
        XCTAssertEqual(30, ctl.shootout()?.size(), "kicks")
        ticks(600, "shootout wait")
        // Ticks change no retained state of the Core: a long wait in the Shootout appends no
        // journal entry, logs nothing, makes no recorder lifecycle call and adds no Period record.
        let j0 = journal.appendCount
        let l0 = logger.lines.count
        let c0 = rec.calls.count
        let p0 = ctl.periodStats().count
        ticks(300, "shootout idle")
        XCTAssertEqual(j0, journal.appendCount, "journal appends from ticks")
        XCTAssertEqual(l0, logger.lines.count, "log lines from ticks")
        XCTAssertEqual(c0, rec.calls.count, "recorder calls from ticks")
        XCTAssertEqual(p0, ctl.periodStats().count, "Period records from ticks")
        ctl.onEndShootoutConfirmed()
        XCTAssertEqual(Id.summary, ctl.getState())
        ctl.onSummaryDone()
        XCTAssertTrue(ctl.onSaveChosen(), "save")
        XCTAssertEqual(Id.preMatch, ctl.getState())
        XCTAssertTrue(rec.saved, "recorder saved")
        XCTAssertEqual(10_440, cost.count, "ticks")
        // 1. Within every phase, the last 30 ticks cost no more than the first 30.
        for g in 0..<groupNames.count {
            let idx = cost.indices.filter { group[$0] == g }
            if idx.count < 60 { continue }
            let early = Double(idx.prefix(30).reduce(0) { $0 + cost[$1] }) / 30
            let late = Double(idx.suffix(30).reduce(0) { $0 + cost[$1] }) / 30
            XCTAssertLessThanOrEqual(late, early, "\(groupNames[g]): late ticks cost \(late) port calls, early \(early)")
        }
        // 2. No tick of the Match costs more than twice an early first-half tick; the extra
        // allowed covers the Period records (at most 4) the live facts sum over.
        guard let g1 = groupNames.firstIndex(where: { $0.hasPrefix("1st half start") }) else {
            return XCTFail("no 1st half group")
        }
        let first = cost.indices.filter { group[$0] == g1 }.prefix(30)
        let baseline = Double(first.reduce(0) { $0 + cost[$1] }) / Double(first.count)
        let worst = cost.indices.max { cost[$0] < cost[$1] }!
        print("tick cost: \(cost.count) ticks, first-half baseline \(baseline) port calls, worst \(cost[worst]) (\(groupNames[group[worst]]))")
        XCTAssertGreaterThan(baseline, 0, "baseline")
        XCTAssertLessThanOrEqual(
            Double(cost[worst]), 2 * baseline,
            "tick \(worst) in \(groupNames[group[worst]]) costs \(cost[worst]), baseline \(baseline)"
        )
    }
}
