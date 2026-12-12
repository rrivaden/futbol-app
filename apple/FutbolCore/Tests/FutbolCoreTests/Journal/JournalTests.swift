// Task 7.5 (Match_Journal, design "Match_Journal and recovery") and Property 2.
import Foundation
import XCTest
@testable import FutbolCore

final class JournalCodecTests: XCTestCase {
    private func roundTrip(_ e: JournalEntry, file: StaticString = #filePath, line: UInt = #line) throws {
        let s = JournalCodec.encode(e)
        XCTAssertFalse(s.contains("\n"), file: file, line: line)
        XCTAssertEqual(try JournalCodec.decode(s), e, s, file: file, line: line)
    }

    func testEntryFormsRoundTrip() throws {
        let m = MetricsSnapshot(timerTimeMs: 10, elapsedTimeMs: 20, distanceM: 1.5, hr: 120, avgHr: 110, maxHr: 150, speedMps: 2.25, maxSpeedMps: 5.5, calories: 7)
        try roundTrip(JournalEntry(t: 0, op: "button", m: m, settings: JournalSettings(halfLen: 45, numPeriods: 2, position: 0, etLen: 15, scoreOn: true, clockDown: false, knockout: false, maxHr: .some(nil)), epochMs: 1_793_000_000_000))
        let st = PeriodStats(period: 1, durationMs: 2_700_000, stoppageMs: 0, playingMs: 2_600_000, sidelineMs: 100_000, distanceM: 4200.5, avgHr: 150, maxHr: 180, maxSpeedMps: 7.5)
        try roundTrip(JournalEntry(t: 2_700_000, op: "endHalfConfirmed", m: m, stats: st, samples: PeriodSamples(hrSum: 300_000, hrCount: 2000, maxHr: 185, maxSpeedMps: 8)))
        try roundTrip(JournalEntry(t: 2_700_000, op: "endHalfConfirmed", m: m, stats: st))
        try roundTrip(JournalEntry(t: 5, op: "recorderLost", args: JournalArgs(elapsedMs: 123_456), m: m))
        try roundTrip(JournalEntry(t: 6, op: "setting", args: JournalArgs(key: "halfLen", value: .int(30))))
        try roundTrip(JournalEntry(t: 7, op: "kick", args: JournalArgs(home: true, scored: false)))
        let s = JournalCodec.encode(JournalEntry(t: 1, op: "undoGoal"))
        XCTAssertEqual(s, #"{"do":"undoGoal","t":1}"#, "nil keys omitted")
    }

    func testStoredValues() throws {
        for v: Stored in [.int(30), .long(4_294_967_326), .bool(true), .double(15.0), .text("15")] {
            try roundTrip(JournalEntry(t: 0, op: "setting", args: JournalArgs(key: "etLen", value: v)))
        }
        XCTAssertTrue(JournalCodec.encode(JournalEntry(t: 0, op: "setting", args: JournalArgs(key: "etLen", value: .double(15.0)))).contains(#""value":{"float":15"#))
    }

    func testDecodeKickoffLine() throws {
        let line = #"{"t":0,"do":"button","m":{"distanceM":0.0,"hr":120,"speedMps":0.0},"settings":{"halfLen":1,"numPeriods":2,"position":0,"scoreOn":true,"clockDown":false,"etLen":1,"knockout":false,"maxHr":null},"epochMs":1793000000000}"#
        let e = try JournalCodec.decode(line)
        XCTAssertEqual(e.settings, JournalSettings(halfLen: 1, numPeriods: 2, position: 0, etLen: 1, scoreOn: true, clockDown: false, knockout: false, maxHr: .some(nil)))
        XCTAssertEqual(e.m?.gps, GpsQuality.none)
        XCTAssertNil(e.m?.hrSensorOk)
        XCTAssertEqual(e.epochMs, 1_793_000_000_000)
    }

    func testUnknownKeysAndDoThrowWithPointer() {
        let cases: [(String, String)] = [
            (#"{"t":0,"do":"goal","x":1}"#, "/x"),
            (#"{"t":0,"do":"goal","m":{"gps":1}}"#, "/m/gps"),
            (#"{"t":0,"do":"endHalfConfirmed","stats":{"period":1,"bogus":2}}"#, "/stats/bogus"),
            (#"{"t":0,"do":"goal","args":{"team":true}}"#, "/args/team"),
            (#"{"t":0,"do":"tick"}"#, "/do"),
        ]
        for (line, ptr) in cases {
            XCTAssertThrowsError(try JournalCodec.decode(line), line) { err in
                XCTAssertEqual((err as? JournalCodecError)?.pointer, ptr, line)
            }
        }
    }
}

final class JournalReplayTests: XCTestCase {
    private func newRig(_ j: FakeJournal? = nil) -> (ControllerRig, FakeJournal) {
        let r = ControllerRig()
        return (r, j ?? r.journal)
    }

    /// A rig on new fakes that shares the store and journal of `live` (a process restart).
    private func restart(_ live: ControllerRig) -> (VectorRigLike, Bool) {
        let n = VectorRigLike(time: live.time, store: live.store, journal: live.journal)
        n.rec.createdAtMs = live.journal.entries.first?.t
        let ok = n.ctl.restore(live.journal.readAll() ?? [], now: live.time.nowMs())
        return (n, ok)
    }

    func testRejectedIntentsAndValuesAppendNothingAndNothingBeforeKickoff() {
        let (r, j) = newRig()
        r.ctl.onGoal(true)
        r.ctl.applyHalfLength(.int(30))
        XCTAssertEqual(j.entries.count, 0, "nothing journaled before kickoff")
        r.ctl.onButton()
        let n = j.entries.count
        r.ctl.onSummaryDone() // not allowed in Playing
        r.ctl.applyHalfLength(.int(99)) // rejected value
        r.ctl.applyHalfLength(.text("30"))
        XCTAssertEqual(j.entries.count, n)
        r.ctl.applyHalfLength(.int(30))
        XCTAssertEqual(j.entries.last?.op, "setting")
        XCTAssertEqual(j.entries.last?.args, JournalArgs(key: "halfLen", value: .int(30)))
        XCTAssertEqual(j.entries.first?.op, "button")
        XCTAssertNotNil(j.entries.first?.settings)
        XCTAssertEqual(j.entries.first?.epochMs, r.time.epochMs() - (r.time.nowMs() - (j.entries.first?.t ?? 0)))
    }

    func testReplayMidPeriodGivesExactClockAndNoSecondAlert() {
        let (r, _) = newRig()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.onButton()
        r.run(30_000)
        r.ctl.onGoal(true)
        r.run(40_000) // past the half: alert fired live
        XCTAssertEqual(r.alr.endOfHalfCount, 1)
        let (n, ok) = restart(r)
        XCTAssertTrue(ok)
        XCTAssertEqual(n.ctl.getState(), .playing)
        XCTAssertEqual(n.ctl.clockMs(), r.ctl.clockMs())
        XCTAssertEqual(n.ctl.homeScore(), 1)
        n.time.advance(1000)
        n.ctl.tick()
        XCTAssertEqual(n.alr.endOfHalfCount, 0, "no second endOfHalf after restore")
        XCTAssertEqual(n.rec.calls, [], "replay creates and starts nothing")
        XCTAssertTrue(n.gps.enabled)
    }

    func testRestoreInEachStateAndGps() {
        for target in [MatchState.Id.halftime, .shootout, .summary, .saveMenu] {
            let (r, _) = newRig()
            r.ctl.applyHalfLength(.int(1))
            r.ctl.applyKnockout(.bool(target == .shootout))
            r.ctl.onButton()
            r.run(61_000)
            switch target {
            case .halftime:
                r.ctl.onEndHalfConfirmed()
            case .shootout:
                r.ctl.onEndHalfConfirmed()
                r.ctl.onButton()
                r.run(61_000)
                r.ctl.onEndHalfConfirmed()
                r.ctl.onPenaltiesChosen()
                r.ctl.onKick(true, true)
            case .summary:
                r.ctl.onButton()
                r.ctl.onStopTapped()
            default:
                r.ctl.onButton()
                r.ctl.onStopTapped()
                r.ctl.onSummaryDone()
            }
            XCTAssertEqual(r.ctl.getState(), target)
            r.time.advance(5000)
            let (n, ok) = restart(r)
            XCTAssertTrue(ok, target.garminName)
            XCTAssertEqual(n.ctl.getState(), target, target.garminName)
            XCTAssertEqual(n.ctl.periodStats(), r.ctl.periodStats(), target.garminName)
            XCTAssertEqual(n.gps.enabled, target != .halftime && target != .shootout, "GPS after restore in \(target.garminName)")
            XCTAssertEqual(n.ctl.halftimeMs(), r.ctl.halftimeMs())
        }
    }

    func testReopenedPeriodMergesSamplesWithAndRestartsWithout() {
        let (r, j) = newRig()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.onButton()
        r.met.hr = 180
        r.met.speedMps = 9
        r.run(61_000)
        r.ctl.onButton()
        r.ctl.onStopTapped() // Summary(STOPPED) would not close; end the last half instead:
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        r.ctl.onButton()
        r.ctl.applyNumPeriods(.int(1))
        r.ctl.onResumeTapped()
        r.ctl.onEndHalfConfirmed() // last Period (numPeriods 1): Summary(FINISHED)
        XCTAssertEqual(r.ctl.endReason(), .finished)
        let liveMax = r.ctl.periodStats()[0].maxHr
        // With samples: a reopened Period keeps max 180 although new HR is lower.
        let (n, _) = restart(r)
        n.ctl.onSummaryDone()
        n.ctl.onResumeChosen()
        n.met.hr = 100
        n.met.speedMps = 1
        n.time.advance(1000)
        n.ctl.tick()
        XCTAssertEqual(n.ctl.periodStats()[0].maxHr, liveMax)
        // Without samples: restarted from the recovery.
        let (r2, _) = newRig()
        for e in j.entries { _ = r2.journal.append(JournalEntry(t: e.t, op: e.op, args: e.args, m: e.m, stats: e.stats, samples: nil, settings: e.settings, epochMs: e.epochMs)) }
        let (n2, _) = restart(r2)
        n2.ctl.onSummaryDone()
        n2.ctl.onResumeChosen()
        n2.met.hr = 100
        n2.time.advance(1000)
        n2.ctl.tick()
        XCTAssertEqual(n2.ctl.periodStats()[0].maxHr, 100)
    }

    func testRestoreRefusals() {
        let (r, _) = newRig()
        r.ctl.onButton()
        r.run(5000)
        let entries = r.journal.entries
        let fresh = VectorRigLike(time: FakeTime(10_000), store: MemoryStore(), journal: FakeJournal())
        XCTAssertFalse(fresh.ctl.restore([], now: 10_000))
        XCTAssertFalse(fresh.ctl.restore(Array(entries.dropFirst()) + [JournalEntry(t: 1, op: "goal", args: JournalArgs(home: true))], now: 10_000))
        var back = entries
        back.append(JournalEntry(t: 0, op: "lock", args: JournalArgs(on: true)))
        back.insert(JournalEntry(t: 10, op: "goal", args: JournalArgs(home: true)), at: 1)
        XCTAssertFalse(fresh.ctl.restore(back, now: 10_000), "t decreases")
        XCTAssertEqual(fresh.ctl.getState(), .preMatch)
        XCTAssertGreaterThanOrEqual(fresh.logger.count("W"), 3)
        XCTAssertFalse(r.ctl.restore(entries, now: 10_000), "not in PreMatch")
        // A kickoff entry without epochMs is accepted; replayed epoch equals t then.
        var noEpoch = entries
        noEpoch[0].epochMs = nil
        let f2 = VectorRigLike(time: FakeTime(10_000), store: MemoryStore(), journal: FakeJournal())
        XCTAssertTrue(f2.ctl.restore(noEpoch, now: 10_000))
        XCTAssertEqual(f2.ctl.kickoffEpochMs(), noEpoch[0].t)
    }

    func testJournalUnchangedByRestoreAndAppendsAfter() {
        let (r, _) = newRig()
        r.ctl.onButton()
        r.run(3000)
        let before = r.journal.entries
        let (n, _) = restart(r)
        XCTAssertEqual(n.journal.entries, before)
        n.ctl.onGoal(false)
        XCTAssertEqual(n.journal.entries.count, before.count + 1)
    }

    func testOverlayCountersAndLostElapsedAfterRestore() {
        let (r, _) = newRig()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.applyKnockout(.bool(true))
        r.ctl.onButton()
        r.run(61_000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onButton()
        r.run(61_000)
        r.ctl.onEndHalfConfirmed()
        r.ctl.onPenaltiesChosen()
        for _ in 0..<3 { r.ctl.onKick(true, true); r.ctl.onKick(false, false) }
        XCTAssertTrue(r.ctl.shootout()?.isDecided() ?? false)
        r.time.advance(2000)
        r.ctl.onRecorderLost()
        let frozen = r.ctl.summaryElapsedMs()
        let (n, ok) = restart(r)
        XCTAssertTrue(ok)
        XCTAssertEqual(n.ctl.decidedCount(), 0)
        XCTAssertEqual(n.ctl.lostCount(), 0)
        XCTAssertTrue(OverlayEvents().poll(n.ctl).isEmpty, "no banner or toast for replayed entries")
        XCTAssertEqual(n.ctl.summaryElapsedMs(), frozen)
        XCTAssertTrue(n.ctl.restoredLost())
        XCTAssertTrue(n.ctl.endRecovered())
        XCTAssertEqual(n.ctl.getState(), .summary)
        XCTAssertEqual(n.ctl.endReason(), .lost)
        XCTAssertEqual(n.journal.entries, [])
        n.ctl.onSummaryDone()
        XCTAssertEqual(n.journal.entries, [], "nothing appended after endRecovered")
    }

    func testEndRecovered() {
        let (r, _) = newRig()
        XCTAssertFalse(r.ctl.endRecovered(), "false in PreMatch")
        r.ctl.applyHalfLength(.int(1))
        r.ctl.onButton()
        r.run(61_000)
        r.ctl.onEndHalfConfirmed()
        r.time.advance(30_000)
        let (n, _) = restart(r)
        n.time.advance(10_000)
        XCTAssertEqual(n.ctl.halftimeMs(), 40_000)
        XCTAssertTrue(n.ctl.endRecovered())
        XCTAssertEqual(n.ctl.getState(), .summary)
        XCTAssertEqual(n.ctl.endReason(), .stopped)
        XCTAssertEqual(n.rec.count("stop"), 0)
        XCTAssertEqual(n.journal.entries, [])
        XCTAssertEqual(n.ctl.halftimeMs(), 0, "halftime clock stopped at endRecovered")
    }

    func testEndRecoveredCanKeepTheJournal() {
        let (r, _) = newRig()
        r.ctl.onButton()
        r.run(5_000)
        let (n, _) = restart(r)
        let kept = n.journal.entries
        XCTAssertFalse(kept.isEmpty)
        XCTAssertTrue(n.ctl.endRecovered(clearJournal: false))
        XCTAssertEqual(n.ctl.getState(), .summary)
        XCTAssertEqual(n.ctl.endReason(), .stopped)
        XCTAssertEqual(n.journal.entries, kept, "the journal is kept for the caller to clear")
        n.ctl.onSummaryDone()
        XCTAssertEqual(n.journal.entries, kept, "appending stopped")
    }

    func testAppendFailureClearsAndStopsUntilNextKickoffAndSaveClears() {
        let (r, j) = newRig()
        r.ctl.onButton()
        j.failNext = true
        r.ctl.onGoal(true)
        XCTAssertEqual(j.entries, [])
        XCTAssertEqual(r.logger.count("E"), 1)
        r.ctl.onGoal(true)
        XCTAssertEqual(j.entries, [], "appending stopped")
        XCTAssertEqual(r.ctl.homeScore(), 2, "the Match goes on")
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        XCTAssertTrue(r.ctl.onSaveChosen())
        r.ctl.onButton()
        XCTAssertEqual(j.entries.map(\.op), ["button"], "appending again from the next kickoff")
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        XCTAssertTrue(r.ctl.onDiscardConfirmed())
        XCTAssertEqual(j.entries, [], "discard clears")
        XCTAssertEqual(r.logger.count("E"), 1)
    }
}

/// The fakes and a controller around a shared time, store and journal (a new process).
final class VectorRigLike {
    let time: FakeTime
    let store: MemoryStore
    let journal: FakeJournal
    let rec: FakeRecorder
    let met: FakeMetrics
    let gps = FakeGps()
    let alr = FakeAlerts()
    let logger = FakeLogger()
    let settings: SettingsModel
    let ctl: MatchController

    init(time: FakeTime, store: MemoryStore, journal: FakeJournal) {
        self.time = time
        self.store = store
        self.journal = journal
        rec = FakeRecorder(time)
        met = FakeMetrics(rec)
        settings = SettingsModel(store)
        settings.load()
        ctl = MatchController(recorder: rec, metrics: met, gps: gps, alerts: alr, time: time, settings: settings, journal: journal, logger: logger)
    }
}

// Feature: multi-platform-watch-apps, Property 2: Journal round trip
// For random intent sequences, restoring the journal on new fakes gives the live controller's
// state, Period, clock, Playing and Sideline time, score, Shootout and closed PeriodStats.
// **Validates: Requirements 4.8**
final class JournalRoundTripPropertyTests: XCTestCase {
    private let iterations = 120
    private let seedBase = 20_000

    private func runSeed(_ seed: Int) -> String? {
        let rng = Prng(seed)
        let r = ControllerRig()
        RandomMatch.kickoff(r, rng)
        for _ in 0..<rng.intIn(1, 40) {
            RandomMatch.step(r, rng, lost: true)
            if r.ctl.getState() == .preMatch { break }
        }
        let live = r.ctl
        if live.getState() == .preMatch { return nil }
        // Encode and decode every line, as the adapter's file does.
        guard let lines = try? r.journal.entries.map({ try JournalCodec.decode(JournalCodec.encode($0)) }) else { return "journal line does not decode" }
        let n = VectorRigLike(time: r.time, store: r.store, journal: FakeJournal())
        n.met.copyValues(from: r.met)
        n.rec.createdAtMs = lines.first?.t
        if !n.ctl.restore(lines, now: r.time.nowMs()) { return "restore refused" }
        let c = n.ctl
        if c.getState() != live.getState() { return "state \(c.getState().garminName) != \(live.getState().garminName)" }
        if c.getPeriod() != live.getPeriod() { return "period" }
        if c.endReason() != live.endReason() { return "endReason \(ks(c.endReason())) != \(ks(live.endReason()))" }
        if c.clockMs() != live.clockMs() { return "clock \(c.clockMs()) != \(live.clockMs())" }
        if c.totalPlayingMs() != live.totalPlayingMs() { return "playing \(ks(c.totalPlayingMs())) != \(ks(live.totalPlayingMs()))" }
        if c.totalSidelineMs() != live.totalSidelineMs() { return "sideline" }
        if c.homeScore() != live.homeScore() || c.awayScore() != live.awayScore() { return "score" }
        if c.shootoutKicks() != live.shootoutKicks() { return "shootout kicks" }
        // Closed Periods only: HR and speed of the open Period are sampled on ticks, which are
        // not journaled (design "Match_Journal and recovery").
        if c.periodTimes() != live.periodTimes() { return "periodTimes \(c.periodTimes()) != \(live.periodTimes())" }
        let ls = live.periodStats(), rs = c.periodStats()
        if ls.count != rs.count { return "PeriodStats count" }
        for (i, t) in live.periodTimes().enumerated() where t.endNowMs != nil && i < ls.count && ls[i] != rs[i] {
            return "closed PeriodStats \(ls[i]) != \(rs[i])"
        }
        if c.halftimeMs() != live.halftimeMs() { return "halftime" }
        if c.isLocked() != live.isLocked() { return "lock" }
        return nil
    }

    func testProperty2JournalRoundTrip() {
        var runs = 0
        for i in 0..<iterations {
            if let err = runSeed(seedBase + i) { XCTFail("Property 2 failed: seed=\(seedBase + i): \(err)") }
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
    }
}
