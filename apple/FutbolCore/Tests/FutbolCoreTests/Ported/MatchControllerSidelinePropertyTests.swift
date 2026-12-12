// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerSidelinePropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerSidelinePropertyTest.mc (in-match-focus-loss-hardening
// Properties 1, 2, 3, 4, 8 and 11; task 3.1 and 3.6 unit tests). Same seeds, step counts,
// draw order and splits as the Garmin test.
// Re-expressed on the FakeRecorder:
// - Garmin live lap values (`livePeriod`, `liveStopSec`, `liveLapPlaySec`, `liveLapSideSec`,
//   `liveTotalPlaySec`, `liveTotalSideSec`) -> `rec.facts` (period, stoppageSec, lapPlayingSec,
//   lapSidelineSec, totalPlayingSec, totalSidelineSec).
// - `closedLapTimes` and the laps in `deviceLaps` closed by the controller (addLap at the next
//   kickoff, save) -> `factsAtLapClose` (one entry on every addLap() and successful save()).
// - `refreshCount` -> `updateFactsCount` (every fact push, so a superset of Garmin's live
//   refreshes; the "at most one per tick" and "none after Save/Discard" bounds still hold).
// - `closedLaps` -> `factsAtLapClose`.
// Garmin-only, omitted (parity.md, task 4.14): the device auto-lap / firmware lap close
// (`externalLapClose`, `deviceAutoLapHasPeriod`, the extLap steps of Property 4) and the FIT
// field table checks of `timeFieldsAndLiveValues` (`FitSchema.FIELD_COUNT`, `inSpec` 10...13).
// The Apple_Core has no ActivityRecording device-lap mechanism and no FIT ids.
// **Validates: Requirements 1.1, 2.1, 13.1**
final class MatchControllerSidelinePropertyTests: XCTestCase {
    private static let seedBase = 61000
    private static let traceSteps = 80
    private static let p2SeedBase = 65000
    private static let p3SeedBase = 66000
    private static let p11SeedBase = 67000
    private static let p4SeedBase = 68000
    private static let p8SeedBase = 69000
    private static let slSteps = 80

    private func ticks(_ r: ControllerRig, _ n: Int) {
        for _ in 0..<n {
            r.time.advance(1000)
            r.ctl.tick()
        }
    }

    /// Live facts as the Garmin live tuple (period, stop, lapPlay, lapSide, totPlay, totSide).
    private func live(_ f: MatchFacts?) -> [Int?] {
        guard let f else { return [nil, nil, nil, nil, nil, nil] }
        return [f.period, f.stoppageSec, f.lapPlayingSec, f.lapSidelineSec, f.totalPlayingSec, f.totalSidelineSec]
    }

    private func checkLive(_ r: ControllerRig, _ exp: [Int], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(exp.map { Optional($0) }, live(r.rec.facts), "\(what): live facts", file: file, line: line)
    }

    // MARK: - Concrete cases

    // Property 1, case 1: the timer keeps running on the Sideline.
    func testTimerRunsOnSideline() {
        let r = ControllerRig()
        r.ctl.onButton() // kickoff
        r.ctl.onButton() // Sideline
        ticks(r, 600)
        XCTAssertTrue(r.rec.started, "Sideline 600 s: rec.started false, calls \(r.rec.calls) timerMs \(r.rec.timerMs())")
    }

    // Property 1, case 2: the timer keeps running in Halftime.
    func testTimerRunsInHalftime() {
        let r = ControllerRig()
        r.ctl.onButton()
        r.ctl.onEndHalfConfirmed()
        XCTAssertEqual(Id.halftime, r.ctl.getState(), "state after End half")
        ticks(r, 900)
        XCTAssertTrue(
            r.rec.started && r.rec.count("stop") == 0,
            "Halftime 900 s: rec.started \(r.rec.started) stops \(r.rec.count("stop")) calls \(r.rec.calls)"
        )
    }

    // Property 2, case 3: one Sideline buzz at the switch.
    func testSidelineCueAtSwitch() {
        let r = ControllerRig()
        r.ctl.onButton()
        r.ctl.onButton()
        XCTAssertTrue(
            r.alr.sidelineOnCount == 1 && r.alr.sidelineOffCount == 0,
            "after the switch: sidelineOnCount \(r.alr.sidelineOnCount) sidelineOffCount \(r.alr.sidelineOffCount)"
        )
    }

    // Property 4, case 4: the session-end lap carries its Period. Garmin checked the H-latch
    // `deviceLaps`; here the lap closed by save on app exit is `factsAtLapClose`.
    func testSessionEndLapHasPeriod() {
        let r = ControllerRig()
        r.ctl.onButton()
        ticks(r, 600)
        r.ctl.onButton() // Sideline
        ticks(r, 60)
        r.ctl.onAppExit()
        let laps = r.rec.factsAtLapClose
        XCTAssertTrue(laps.count == 1 && laps[0]?.period == 1, "onAppExit from the Sideline: factsAtLapClose \(laps)")
    }

    // Property 4, case 5 (Garmin `deviceAutoLapHasPeriod`): omitted, Garmin-only. It closes a
    // lap through the fake's `externalLapClose()` (a Run auto-lap by the device firmware);
    // the Apple_Core has no device-lap mechanism.

    // Property 3, case 6: the live lap values are set after a tick. The Garmin FIT field table
    // part (`FitSchema.FIELD_COUNT == 14`, `inSpec(10...13)`) is Garmin-only and omitted.
    func testTimeFieldsAndLiveValues() {
        let r = ControllerRig()
        r.ctl.onButton()
        let n = r.rec.updateFactsCount
        ticks(r, 1)
        XCTAssertNotNil(r.rec.facts, "after kickoff + 1 tick: facts nil, updateFactsCount \(r.rec.updateFactsCount)")
        XCTAssertTrue(r.rec.updateFactsCount > n, "tick pushed no live facts")
    }

    // Task 3.1 unit test (Property 11 read model).
    func testSidelineTimePerPeriodAndTotal() {
        let r = ControllerRig()
        let c = r.ctl
        c.onButton()
        ticks(r, 10)
        c.onButton() // Sideline
        ticks(r, 30)
        c.onEndHalfConfirmed() // from the Sideline -> Halftime
        ticks(r, 120)
        XCTAssertEqual(Id.halftime, c.getState(), "state after End half")
        var st = c.periodStats()
        XCTAssertTrue(st.count == 1 && st[0].sidelineMs == 30000 && st[0].playingMs == 10000, "Halftime: periodStats \(st)")
        c.onButton() // next kickoff
        ticks(r, 20)
        c.onButton() // Sideline
        ticks(r, 45)
        c.onButton() // On pitch
        ticks(r, 5)
        st = c.periodStats()
        XCTAssertTrue(st.count == 2 && st[0].sidelineMs == 30000 && st[1].sidelineMs == 45000, "Period 2: periodStats \(st)")
        XCTAssertEqual(45000, c.periodSidelineMs(), "periodSidelineMs")
        XCTAssertEqual(75000, c.totalSidelineMs(), "totalSidelineMs")
        XCTAssertTrue(
            c.periodPlayingMs() == 25000 && c.totalPlayingMs() == 35000,
            "periodPlayingMs \(c.periodPlayingMs()) totalPlayingMs \(ks(c.totalPlayingMs()))"
        )
    }

    // MARK: - Live refresh unit tests (task 3.6)

    // Property 4: kickoff, stoppage, Halftime freeze, next kickoff and the closed lap times.
    func testLiveValuesAcrossPeriods() {
        let r = ControllerRig()
        let c = r.ctl
        c.applyHalfLength(sInt(1))
        c.onButton()
        checkLive(r, [1, 0, 0, 0, 0, 0], "after kickoff")
        ticks(r, 50)
        c.onButton() // Sideline
        ticks(r, 10)
        c.onButton() // On pitch
        ticks(r, 20) // clock 80 s: 20 s of stoppage
        checkLive(r, [1, 20, 70, 10, 70, 10], "in stoppage")
        c.onEndHalfConfirmed()
        ticks(r, 120)
        checkLive(r, [1, 20, 70, 10, 70, 10], "Halftime")
        c.onButton() // next kickoff
        checkLive(r, [2, 0, 0, 0, 70, 10], "after the next kickoff")
        let lt = r.rec.factsAtLapClose
        XCTAssertTrue(
            lt.count == 1 && lt[0]?.lapPlayingSec == 70 && lt[0]?.lapSidelineSec == 10,
            "factsAtLapClose at addLap \(lt)"
        )
        ticks(r, 30)
        c.onButton() // Sideline
        ticks(r, 5)
        checkLive(r, [2, 0, 30, 5, 100, 15], "Period 2")
    }

    // Property 4: Summary entry sets the final values while the timer runs; Save closes the lap
    // with them; no fact push after Save.
    func testLiveValuesAtSummaryAndSave() {
        let r = ControllerRig()
        let c = r.ctl
        c.onButton()
        ticks(r, 100)
        c.onButton() // Sideline
        ticks(r, 20)
        c.onStopTapped() // Summary(STOPPED)
        checkLive(r, [1, 0, 100, 20, 100, 20], "Summary entry")
        ticks(r, 30)
        checkLive(r, [1, 0, 100, 20, 100, 20], "Summary + 30 s")
        c.onSummaryDone()
        XCTAssertTrue(c.onSaveChosen(), "save failed")
        // Garmin deviceLaps (period, -, play, side) and closedLapTimes (play, side) at save.
        let lt = r.rec.factsAtLapClose
        XCTAssertTrue(
            lt.count == 1 && lt[0]?.period == 1 && lt[0]?.lapPlayingSec == 100 && lt[0]?.lapSidelineSec == 20,
            "factsAtLapClose at save \(lt)"
        )
        let n = r.rec.updateFactsCount
        ticks(r, 10)
        XCTAssertEqual(n, r.rec.updateFactsCount, "updateFactsCount after Save")
    }

    // Property 4: no fact push after Discard.
    func testNoLiveRefreshAfterDiscard() {
        let r = ControllerRig()
        let c = r.ctl
        c.onButton()
        ticks(r, 10)
        c.onButton()
        c.onStopTapped()
        c.onSummaryDone()
        XCTAssertTrue(c.onDiscardConfirmed(), "discard failed")
        let n = r.rec.updateFactsCount
        ticks(r, 10)
        XCTAssertEqual(n, r.rec.updateFactsCount, "updateFactsCount after Discard")
    }

    // MARK: - Scoped property (C_timer)

    private final class TimerTrace {
        let seed: Int
        let rng: Prng
        let r = ControllerRig()
        var step = 0
        let ko: Bool

        init(_ seed: Int) {
            self.seed = seed
            rng = Prng(seed)
            ko = rng.bool()
            r.ctl.applyKnockout(.bool(ko))
            r.ctl.applyScoreEnabled(.bool(rng.bool()))
            r.ctl.applyHalfLength(sInt(rng.intIn(1, 10)))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("seed \(seed) step \(step) ko \(ko) state \(r.ctl.getState()) period \(r.ctl.getPeriod()): \(msg) calls \(r.rec.calls)")
        }

        func advance() {
            r.time.advance(Int64(1000 * rng.intIn(1, 180)))
            r.ctl.tick()
        }

        func act() {
            let c = r.ctl
            let a = rng.intIn(0, 9)
            switch c.getState() {
            case .playing:
                if a <= 3 { advance() } else if a <= 6 { c.onButton() } else if a == 7 { c.onGoal(rng.bool()) } else { c.onEndHalfConfirmed() }
            case .paused:
                if a <= 3 {
                    advance()
                } else if a <= 5 {
                    c.onButton()
                } else if a == 6 {
                    c.onResumeTapped()
                } else if a <= 8 {
                    c.onEndHalfConfirmed()
                } else if rng.intIn(0, 3) == 0 {
                    c.onStopTapped()
                } else {
                    advance()
                }
            case .halftime:
                if a <= 4 { advance() } else if a <= 8 { c.onButton() } else { c.onEndMatchConfirmed() }
            case .fullTime:
                if a <= 2 { advance() } else if a <= 5 { c.onExtraTimeChosen() } else if a <= 8 { c.onPenaltiesChosen() } else { c.onFullTimeEndMatch() }
            case .shootout:
                if a <= 1 { advance() } else if a <= 8 { c.onKick(rng.bool(), rng.bool()) } else { c.onEndShootoutConfirmed() }
            default:
                advance()
            }
        }

        func run() throws {
            r.ctl.onButton()
            if r.ctl.getState() != .playing { throw failure("kickoff failed") }
            step = 1
            while step <= MatchControllerSidelinePropertyTests.traceSteps {
                act()
                if r.ctl.getState() == .summary { return }
                if !r.rec.started { throw failure("Session timer stopped before Summary") }
                if r.rec.count("start") != 1 || r.rec.count("stop") != 0 {
                    throw failure("start \(r.rec.count("start")) stop \(r.rec.count("stop")) before Summary")
                }
                step += 1
            }
        }
    }

    private func runRange(
        _ what: String, _ from: Int, _ to: Int, maxFailures: Int = Int.max,
        file: StaticString = #filePath, line: UInt = #line, _ one: (Int) throws -> Void
    ) {
        var msgs: [String] = []
        var failed = 0
        for i in from..<to {
            do {
                try one(i)
            } catch {
                failed += 1
                if msgs.count < 3 { msgs.append("\(error)") }
                if failed >= maxFailures { break }
            }
        }
        if failed > 0 { XCTFail("\(what): \(failed) failing traces\n" + msgs.joined(separator: "\n"), file: file, line: line) }
    }

    private func runTimerRange(_ from: Int, _ to: Int) {
        runRange("seeds \(Self.seedBase + from)...\(Self.seedBase + to - 1)", from, to) { try TimerTrace(Self.seedBase + $0).run() }
    }

    // Property 1: Session timer runs for the whole Match.
    func testTimerRunsUntilSummaryA() { runTimerRange(0, 25) }
    func testTimerRunsUntilSummaryB() { runTimerRange(25, 50) }
    func testTimerRunsUntilSummaryC() { runTimerRange(50, 75) }
    func testTimerRunsUntilSummaryD() { runTimerRange(75, 100) }

    // MARK: - Properties 2, 3, 4 and 11

    // One random trace from kickoff through Sideline switches, ticks, goals, End half, next
    // kickoff, Extra time, Penalties, kicks, every Summary entry, Resume from the Save menu and
    // Save or Discard, with random out-of-state intents and lock toggles. Model: a sideline
    // stopwatch per Period (tick advances spent in PAUSED). prop selects the property checked.
    private final class SlTrace {
        let seed: Int
        let prop: Int
        let rng: Prng
        let r = ControllerRig()
        var step = 0
        var action = ""
        var actArg: Int64 = 0
        var side: [Int64] = [0, 0, 0, 0] // model PAUSED ms per Period (index k - 1)
        var expOn = 0
        var expOff = 0
        var expLap: [Int]? // [play s, side s] expected for a lap closed by this step
        var lapsBefore = 0
        var breakSide: Int64?
        var summarySide: Int64?
        var prevPeriod = 0

        init(_ seed: Int, _ prop: Int) {
            self.seed = seed
            self.prop = prop
            rng = Prng(seed)
            r.ctl.applyKnockout(.bool(rng.bool()))
            r.ctl.applyScoreEnabled(.bool(rng.bool()))
            r.ctl.applyHalfLength(sInt(rng.intIn(1, 10)))
            r.ctl.applyNumPeriods(sInt(rng.intIn(1, 2)))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure(
                "Property \(prop) seed \(seed) step \(step) action \(action) \(actArg) state \(r.ctl.getState()) " +
                    "period \(r.ctl.getPeriod()): \(msg) model side \(side)"
            )
        }

        func inSession() -> Bool { r.ctl.getState() != .preMatch }

        func isBreak(_ s: Id) -> Bool { s == .halftime || s == .fullTime || s == .shootout }

        func advance() {
            let dt = Int64(1000 * rng.intIn(1, 180))
            if r.ctl.getState() == .paused {
                side[r.ctl.getPeriod() - 1] += dt
            }
            action = "tick"
            actArg = dt
            r.time.advance(dt)
            r.ctl.tick()
        }

        func button() {
            let s = r.ctl.getState()
            if s == .playing { expOn += 1 } else if s == .paused { expOff += 1 }
            action = "button"
            r.ctl.onButton()
        }

        func resumeTap() {
            if r.ctl.getState() == .paused && !r.ctl.isLocked() { expOff += 1 }
            action = "resumeTap"
            r.ctl.onResumeTapped()
        }

        func noise() {
            let c = r.ctl
            let a = rng.intIn(0, 13)
            action = "noise"
            actArg = Int64(a)
            switch a {
            case 0: resumeTap()
            case 1: c.onStopTapped()
            case 2: c.onEndHalfConfirmed()
            case 3: c.onGoal(rng.bool())
            case 4: c.onUndoGoal()
            case 5: c.onKick(rng.bool(), rng.bool())
            case 6: c.onUndoKick()
            case 7: c.onExtraTimeChosen()
            case 8: c.onPenaltiesChosen()
            case 9: c.onEndMatchConfirmed()
            case 10: c.onSummaryDone()
            case 11: c.setLocked(rng.bool())
            case 12: c.onResumeChosen()
            default: button()
            }
        }

        func act() {
            let c = r.ctl
            if rng.intIn(0, 9) == 0 {
                noise()
                return
            }
            let a = rng.intIn(0, 9)
            switch c.getState() {
            case .playing:
                if a <= 3 {
                    advance()
                } else if a <= 6 {
                    button()
                } else if a == 7 {
                    action = "goal"
                    c.onGoal(rng.bool())
                } else {
                    action = "endHalf"
                    c.onEndHalfConfirmed()
                }
            case .paused:
                if a <= 3 || a == 9 {
                    advance()
                } else if a <= 5 {
                    button()
                } else if a == 6 {
                    resumeTap()
                } else if a == 7 {
                    action = "endHalf"
                    c.onEndHalfConfirmed()
                } else {
                    action = "stop"
                    c.onStopTapped()
                }
            case .halftime:
                if a <= 4 {
                    advance()
                } else if a <= 8 {
                    button()
                } else {
                    action = "endMatch"
                    c.onEndMatchConfirmed()
                }
            case .fullTime:
                if a <= 2 {
                    advance()
                } else if a <= 5 {
                    action = "extraTime"
                    c.onExtraTimeChosen()
                } else if a <= 8 {
                    action = "penalties"
                    c.onPenaltiesChosen()
                } else {
                    action = "fullTimeEnd"
                    c.onFullTimeEndMatch()
                }
            case .shootout:
                if a <= 1 {
                    advance()
                } else if a <= 8 {
                    action = "kick"
                    c.onKick(rng.bool(), rng.bool())
                } else {
                    action = "endShootout"
                    c.onEndShootoutConfirmed()
                }
            case .summary:
                if a <= 3 {
                    advance()
                } else if a <= 6 {
                    action = "summaryDone"
                    c.onSummaryDone()
                } else {
                    button()
                }
            case .saveMenu:
                if a <= 5 {
                    action = "resume"
                    c.onResumeChosen()
                } else if a == 6 {
                    advance()
                } else if a <= 8 {
                    action = "save"
                    c.onSaveChosen()
                } else {
                    action = "discard"
                    c.onDiscardConfirmed()
                }
            default:
                advance()
            }
        }

        // In a Break or the Save menu the next lap close (next kickoff, Save) must carry the
        // last record's times.
        func beforeStep() {
            lapsBefore = r.rec.factsAtLapClose.count
            prevPeriod = r.ctl.getPeriod()
            expLap = nil
            let s = r.ctl.getState()
            if s == .halftime || s == .saveMenu, let last = r.ctl.periodStats().last {
                expLap = [MatchFacts.secU16(last.playingMs), MatchFacts.secU16(last.sidelineMs)]
            }
        }

        func checkPeriods() throws {
            let st = r.ctl.periodStats()
            let n = r.ctl.getPeriod()
            if n < 1 || n > 4 || st.count != n { throw failure("periodStats size \(st.count) for period \(n)") }
            for k in 0..<n where st[k].sidelineMs != side[k] {
                throw failure("periodStats()[\(k)].sidelineMs \(st[k].sidelineMs), model \(side[k])")
            }
        }

        func modelTotal() -> Int64 { side.reduce(0, +) }

        func check2() throws {
            if r.alr.sidelineOnCount != expOn || r.alr.sidelineOffCount != expOff {
                throw failure("sidelineOnCount \(r.alr.sidelineOnCount) sidelineOffCount \(r.alr.sidelineOffCount), model \(expOn) / \(expOff)")
            }
        }

        // Property 3: per-Period sidelineMs, live time facts and closed lap times.
        func check3() throws {
            let lt = r.rec.factsAtLapClose
            if lt.count != lapsBefore {
                guard let e = expLap, lt.count == lapsBefore + 1 else {
                    throw failure("factsAtLapClose \(lapsBefore) -> \(lt.count) entries, expected \(String(describing: expLap))")
                }
                guard let got = lt[lt.count - 1], got.lapPlayingSec == e[0], got.lapSidelineSec == e[1] else {
                    throw failure("factsAtLapClose last \(String(describing: lt[lt.count - 1])), expected \(e)")
                }
            }
            if !inSession() { return }
            try checkPeriods()
            let c = r.ctl
            guard let tp = c.totalPlayingMs(), let ts = c.totalSidelineMs() else { throw failure("totals nil in a Session") }
            if c.periodSidelineMs() != side[c.getPeriod() - 1] { throw failure("periodSidelineMs \(c.periodSidelineMs())") }
            guard let f = r.rec.facts,
                  f.lapPlayingSec == MatchFacts.secU16(c.periodPlayingMs()),
                  f.lapSidelineSec == MatchFacts.secU16(c.periodSidelineMs()),
                  f.totalPlayingSec == MatchFacts.secU16(tp),
                  f.totalSidelineSec == MatchFacts.secU16(ts)
            else {
                throw failure(
                    "live \(String(describing: r.rec.facts)), read model play \(c.periodPlayingMs()) side \(c.periodSidelineMs()) totals \(tp) / \(ts)"
                )
            }
        }

        // Property 11: totals, Break freeze, Summary freeze and continuation.
        func check11(_ prev: Id) throws {
            if !inSession() { return }
            try checkPeriods()
            let c = r.ctl
            let ts = c.totalSidelineMs()
            let st = c.periodStats()
            let sum = st.reduce(Int64(0)) { $0 + $1.sidelineMs }
            let mt = modelTotal()
            guard let ts, ts == sum, ts == mt else {
                throw failure("totalSidelineMs \(ks(ts)), sum of Periods \(sum), model \(mt)")
            }
            let s = c.getState()
            if isBreak(s) {
                let last = st[st.count - 1].sidelineMs
                if last != side[c.getPeriod() - 1] { throw failure("Break: last record sidelineMs \(last), model \(side[c.getPeriod() - 1])") }
                if let b = breakSide {
                    if last != b { throw failure("Break: sidelineMs changed \(b) -> \(last)") }
                } else {
                    breakSide = last
                }
            } else {
                breakSide = nil
            }
            let inSummary = s == .summary || s == .saveMenu
            let fz = summarySide
            if inSummary {
                if let fz {
                    if ts != fz { throw failure("Summary: totalSidelineMs changed \(fz) -> \(ts)") }
                } else {
                    summarySide = ts
                }
            } else {
                if let fz, prev == .summary || prev == .saveMenu, ts != fz {
                    throw failure("Resume: totalSidelineMs \(ts), frozen value \(fz)")
                }
                summarySide = nil
            }
        }

        // Property 4: every lap the controller closed in this step (addLap at the next kickoff,
        // save) carries the Period before the step (Garmin checked `deviceLaps`, which also held
        // the Garmin-only device lap closes). In a Session the live lap facts equal the read model.
        func check4() throws {
            let lt = r.rec.factsAtLapClose
            for i in lapsBefore..<lt.count {
                guard let p = lt[i]?.period, p == prevPeriod else {
                    throw failure("factsAtLapClose[\(i)] \(String(describing: lt[i])), expected period \(prevPeriod)")
                }
            }
            if !inSession() { return }
            let c = r.ctl
            guard let f = r.rec.facts,
                  f.period == c.getPeriod(),
                  f.stoppageSec == MatchFacts.secU16(c.stoppageMs()),
                  f.lapPlayingSec == MatchFacts.secU16(c.periodPlayingMs()),
                  f.lapSidelineSec == MatchFacts.secU16(c.periodSidelineMs())
            else {
                throw failure(
                    "live \(String(describing: r.rec.facts)), read model period \(c.getPeriod()) stoppageMs \(c.stoppageMs()) " +
                        "play \(c.periodPlayingMs()) side \(c.periodSidelineMs())"
                )
            }
        }

        func check(_ prev: Id) throws {
            switch prop {
            case 2: try check2()
            case 3: try check3()
            case 4: try check4()
            default: try check11(prev)
            }
        }

        // Property 4 steps: Garmin closes a device lap (`externalLapClose`, Run auto-lap or
        // firmware save) in about one step in six. That device lap is Garmin-only; the draw is
        // kept so the traces match the Garmin test, and the step does nothing to the controller
        // (as on Garmin, where only the fake recorder changed).
        func doStep() {
            if prop == 4 && rng.intIn(0, 5) == 0 {
                action = "extLap (Garmin-only, no-op)"
                return
            }
            act()
        }

        func run() throws {
            button() // kickoff
            if r.ctl.getState() != .playing { throw failure("kickoff failed") }
            try check(.preMatch)
            step = 1
            while step <= MatchControllerSidelinePropertyTests.slSteps {
                let prev = r.ctl.getState()
                beforeStep()
                doStep()
                try check(prev)
                if !inSession() { return } // saved or discarded
                step += 1
            }
        }
    }

    private func runSlRange(_ prop: Int, _ base: Int, _ from: Int, _ to: Int) {
        runRange("Property \(prop) seeds \(base + from)...\(base + to - 1)", from, to) { try SlTrace(base + $0, prop).run() }
    }

    // Property 2: Sideline switch cue.
    func testSidelineCueCountsA() { runSlRange(2, Self.p2SeedBase, 0, 25) }
    func testSidelineCueCountsB() { runSlRange(2, Self.p2SeedBase, 25, 50) }
    func testSidelineCueCountsC() { runSlRange(2, Self.p2SeedBase, 50, 75) }
    func testSidelineCueCountsD() { runSlRange(2, Self.p2SeedBase, 75, 100) }

    // Property 3: Sideline time and the time facts.
    func testSidelineTimeFieldsA() { runSlRange(3, Self.p3SeedBase, 0, 25) }
    func testSidelineTimeFieldsB() { runSlRange(3, Self.p3SeedBase, 25, 50) }
    func testSidelineTimeFieldsC() { runSlRange(3, Self.p3SeedBase, 50, 75) }
    func testSidelineTimeFieldsD() { runSlRange(3, Self.p3SeedBase, 75, 100) }

    // Property 11: Sideline time shown equals the sideline stopwatch.
    func testSidelineShownA() { runSlRange(11, Self.p11SeedBase, 0, 25) }
    func testSidelineShownB() { runSlRange(11, Self.p11SeedBase, 25, 50) }
    func testSidelineShownC() { runSlRange(11, Self.p11SeedBase, 50, 75) }
    func testSidelineShownD() { runSlRange(11, Self.p11SeedBase, 75, 100) }

    // Property 4: Lap values current while the timer runs.
    func testLiveLapValuesA() { runSlRange(4, Self.p4SeedBase, 0, 25) }
    func testLiveLapValuesB() { runSlRange(4, Self.p4SeedBase, 25, 50) }
    func testLiveLapValuesC() { runSlRange(4, Self.p4SeedBase, 50, 75) }
    func testLiveLapValuesD() { runSlRange(4, Self.p4SeedBase, 75, 100) }

    // MARK: - Property 8: bounded work per tick

    // One long Match played to Save; every tick does at most one metrics read, one fact push
    // (Garmin: live refresh) and one vibration; structures stay bounded by Periods, goals, kicks.
    private final class BoundTrace {
        let maxSteps = 600
        let seed: Int
        let rng: Prng
        let r = ControllerRig()
        var step = 0
        var ticks = 0
        var kickoffAt: Int64 = 0
        var stopTarget: Int64 = 0
        var breakTicks = 0
        var goalCalls = 0
        var kickTries = 0
        let budgetMs: Int64
        let kickTarget: Int

        init(_ seed: Int) {
            self.seed = seed
            rng = Prng(seed)
            r.ctl.applyKnockout(.bool(rng.intIn(0, 3) != 0))
            r.ctl.applyScoreEnabled(.bool(rng.intIn(0, 3) != 0))
            r.ctl.applyHalfLength(sInt(rng.intIn(1, 45)))
            r.ctl.applyNumPeriods(sInt(rng.intIn(1, 2)))
            r.ctl.applyEtLength(sInt(rng.intIn(1, 15)))
            budgetMs = Int64(60000 * rng.intIn(10, 120))
            kickTarget = rng.intIn(0, 70)
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("Property 8 seed \(seed) step \(step) tick \(ticks) state \(r.ctl.getState()) period \(r.ctl.getPeriod()): \(msg)")
        }

        func vibrations() -> Int {
            let a = r.alr
            return a.endOfHalfCount + a.goalTickCount + a.shootoutDecidedCount + a.sidelineOnCount + a.sidelineOffCount
        }

        func tick() throws {
            let reads = r.met.readCount
            let pushes = r.rec.updateFactsCount
            let vib = vibrations()
            r.time.advance(Int64(1000 * rng.intIn(1, 120)))
            r.ctl.tick()
            ticks += 1
            let dr = r.met.readCount - reads
            let df = r.rec.updateFactsCount - pushes
            let dv = vibrations() - vib
            if dr > 1 || df > 1 || dv > 1 { throw failure("one tick: \(dr) metrics reads, \(df) fact pushes, \(dv) vibrations") }
        }

        func over() -> Bool { r.time.nowMs() - kickoffAt >= budgetMs }

        func inPeriod() throws {
            let c = r.ctl
            if over() || c.clockMs() >= c.periodLengthMs() + stopTarget {
                c.onEndHalfConfirmed()
                stopTarget = Int64(60000 * rng.intIn(0, 5))
                breakTicks = rng.intIn(0, 3)
                return
            }
            let a = rng.intIn(0, 9)
            if a <= 6 {
                try tick()
            } else if a == 7 {
                c.onButton()
            } else if a == 8 {
                goalCalls += 1
                c.onGoal(rng.bool())
            } else {
                c.onUndoGoal()
            }
        }

        func act() throws {
            let c = r.ctl
            switch c.getState() {
            case .playing, .paused: try inPeriod()
            case .halftime:
                if over() {
                    c.onEndMatchConfirmed()
                } else if breakTicks > 0 {
                    breakTicks -= 1
                    try tick()
                } else {
                    c.onButton() // next kickoff
                }
            case .fullTime:
                if !over() && rng.bool() {
                    c.onExtraTimeChosen()
                    breakTicks = rng.intIn(0, 3)
                }
                if c.getState() == .fullTime { c.onPenaltiesChosen() }
                if c.getState() == .fullTime { c.onFullTimeEndMatch() }
            case .shootout:
                if kickTries >= kickTarget {
                    c.onEndShootoutConfirmed()
                } else if rng.intIn(0, 4) == 0 {
                    try tick()
                } else {
                    c.onKick(kickTries % 2 == 0, rng.bool())
                    kickTries += 1
                }
            case .summary:
                try tick()
                c.onSummaryDone()
            case .saveMenu:
                c.onSaveChosen()
            default:
                try tick()
            }
        }

        func checkBounds() throws {
            let c = r.ctl
            let n = c.getPeriod()
            let maxP = c.numPeriods() + 2
            if n > maxP { throw failure("period \(n) above \(maxP)") }
            let laps = r.rec.factsAtLapClose.count
            if laps > n && c.getState() != .preMatch { throw failure("factsAtLapClose \(laps) for period \(n)") }
            if c.getState() == .preMatch { return }
            let st = c.periodStats()
            if st.count > n { throw failure("periodStats size \(st.count) for period \(n)") }
            if let sc = c.score(), sc.home() + sc.away() > goalCalls {
                throw failure("score \(sc.home())-\(sc.away()) above \(goalCalls) goals")
            }
            if let sh = c.shootout(), sh.size() > kickTries || sh.size() > 2 * Shootout.maxKicks {
                throw failure("shootout size \(sh.size()) after \(kickTries) kicks")
            }
        }

        func run() throws {
            kickoffAt = r.time.nowMs()
            r.ctl.onButton()
            if r.ctl.getState() != .playing { throw failure("kickoff failed") }
            stopTarget = Int64(60000 * rng.intIn(0, 5))
            step = 1
            while step <= maxSteps {
                try act()
                try checkBounds()
                if r.ctl.getState() == .preMatch { return } // saved
                step += 1
            }
            throw failure("no Save after \(maxSteps) steps")
        }
    }

    // Garmin stops a range after 3 failures (the first counterexamples are logged).
    private func runBoundRange(_ from: Int, _ to: Int) {
        runRange("Property 8 seeds \(Self.p8SeedBase + from)...\(Self.p8SeedBase + to - 1)", from, to, maxFailures: 3) {
            try BoundTrace(Self.p8SeedBase + $0).run()
        }
    }

    func testBoundedWorkA() { runBoundRange(0, 10) }
    func testBoundedWorkB() { runBoundRange(10, 20) }
    func testBoundedWorkC() { runBoundRange(20, 30) }
    func testBoundedWorkD() { runBoundRange(30, 40) }
    func testBoundedWorkE() { runBoundRange(40, 50) }
    func testBoundedWorkF() { runBoundRange(50, 60) }
    func testBoundedWorkG() { runBoundRange(60, 70) }
    func testBoundedWorkH() { runBoundRange(70, 80) }
    func testBoundedWorkI() { runBoundRange(80, 90) }
    func testBoundedWorkJ() { runBoundRange(90, 100) }
}
