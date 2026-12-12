// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP7Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP7Test.mc.
// Feature: futbol-activity-tracker, Property 7: Exactly one lap per Period played
//
// For any sequence ending in Save, or in an app exit during Halftime, addLap() is called p - 1
// times (p: last Period reached) and the saved session has exactly p laps, Periods 1...p in
// order, each with its Stoppage Time. A Resume after the last End Half adds no lap; End Match
// in Halftime after Period k saves k laps. Same seeds and op tables as the Garmin test.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose` (period, stoppageSec).
// The Garmin "each addLap is preceded by setLapFields" check has no Kotlin counterpart (the
// recorder takes one MatchFacts via updateFacts); the per-lap period/stoppage equality covers
// the facts current at each lap close.
// **Validates: Requirements 5.1, 5.3, 6.8, 6.10, 7.8, 9.3**
final class MatchControllerP7Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var reason: EndReason? = nil
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var halfLen = 45
        lazy var lockedOn = false
        lazy var clockMs = Int64(0)
        lazy var running = false
        lazy var laps = [(Int, Int)]()
        lazy var saved = false

        func inPeriod() -> Bool { return state == Id.playing || state == Id.paused }

        func minNumPeriods() -> Int {
            if inPeriod() || state == Id.summary || state == Id.saveMenu { return period }
            if state == Id.halftime { return period + 1 }
            return 1
        }

        func lapNow() -> (Int, Int) {
            var s = clockMs - halfLen * Int64(60000)
            return (period, ((s > 0) ? (s / 1000).toInt() : 0))
        }

        func kickoff(_ p: Int) {
            state = Id.playing
            reason = nil
            period = p
            clockMs = 0
            running = true
        }

        func button() {
            switch state {
                case Id.preMatch:
                    lockedOn = false
                    kickoff(1)
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    laps.add(lapNow())
                    kickoff(period + 1)
                case Id.summary:
                    state = Id.saveMenu
                default:
                    break
            }
        }

        func resumeTap() {
            if state == Id.paused && !lockedOn { state = Id.playing }
        }

        func stopTap() {
            if (state == Id.paused && !lockedOn) {
                state = Id.summary
                reason = EndReason.stopped
                lockedOn = false
            }
        }

        func endHalf() {
            if !inPeriod() { return }
            running = false
            if (period < numPeriods) {
                state = Id.halftime
            } else {
                state = Id.summary
                reason = EndReason.finished
                lockedOn = false
            }
        }

        func summaryDone() {
            if state == Id.summary { state = Id.saveMenu }
        }

        func endMatch() {
            if (state == Id.halftime) {
                state = Id.summary
                reason = EndReason.endedAtHalftime
                lockedOn = false
            }
        }

        func resumeChosen() {
            if (state == Id.saveMenu && reason == EndReason.endedAtHalftime) {
                state = Id.halftime
                reason = nil
                if numPeriods <= period { numPeriods = period + 1 }
            } else if (state == Id.saveMenu) {
                state = Id.playing
                reason = nil
                running = true
            }
        }

        func save(_ success: Bool) {
            if (state == Id.saveMenu && success) {
                laps.add(lapNow())
                saved = true
                state = Id.preMatch
            }
        }

        func appExitInHalftime() {
            if (state == Id.halftime) {
                laps.add(lapNow())
                saved = true
                lockedOn = false
                state = Id.preMatch
            }
        }

        func setLocked(_ on: Bool) {
            if (!on) {
                lockedOn = false
            } else if (inPeriod() || state == Id.halftime) {
                lockedOn = true
            }
        }

        func advance(_ ms: Int64) {
            if running { clockMs += ms }
        }
    }



    private func genAdvance(_ rng: Prng) -> Int64 {
        var kind = rng.intIn(0, 3)
        if kind == 0 { return rng.intIn(0, 1500).toLong() }
        if kind == 3 { return rng.intIn(0, 30 * 60000).toLong() }
        return rng.intIn(0, 5 * 60000).toLong()
    }

    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        var c = r.ctl
        if c.getState() != m.state { return "state \(ks(c.getState())) != model \(ks(m.state))" }
        if c.getPeriod() != (((m.saved) ? 0 : m.period)) { return "period \(ks(c.getPeriod())) != model \(ks(m.period))" }
        if c.isLocked() != m.lockedOn { return "locked \(ks(c.isLocked())) != model \(ks(m.lockedOn))" }
        if !m.saved && c.clockMs() != m.clockMs { return "clockMs \(ks(c.clockMs())) != model \(ks(m.clockMs))" }
        if (c.minNumPeriods() != m.minNumPeriods()) {
            return "minNumPeriods \(ks(c.minNumPeriods())) != model \(ks(m.minNumPeriods()))"
        }
        if (r.rec.factsAtLapClose.count != m.laps.count) {
            return "closedLaps \(ks(r.rec.factsAtLapClose.count)) != model \(ks(m.laps.count))"
        }
        return nil
    }

    private func trySave(_ r: ControllerRig, _ m: Model, _ failIt: Bool) -> String {
        r.rec.failSave = failIt
        var inMenu = m.state == Id.saveMenu
        var ok = r.ctl.onSaveChosen()
        r.rec.failSave = false
        m.save(!failIt)
        if ok != (inMenu && !failIt) { return "!save returned \(ks(ok)) (fail \(ks(failIt)), menu \(ks(inMenu)))" }
        return "save fail=\(ks(failIt))"
    }

    private func setNumPeriods(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var min = m.minNumPeriods()
        if min > 4 { return "numPeriods skipped" }
        var v = rng.intIn(min, 4)
        if !r.ctl.applyNumPeriods(v) { return "!applyNumPeriods \(ks(v)) rejected (min \(ks(min)))" }
        m.numPeriods = v
        return "numPeriods \(ks(v))"
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 6) {
            c.onButton(); m.button(); return "button"
        } else if (k < 8) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 10) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 19) {
            return trySave(r, m, true)
        } else if (k < 20) {
            r.rec.failDiscard = true
            var dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            if dOk { return "!discard returned true with failDiscard" }
            return "discard fail"
        } else if (k < 22) {
            var on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked \(ks(on))"
        } else if (k < 23) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 25) {
            return setNumPeriods(rng, r, m)
        } else if (k < 26) {
            var len = rng.intIn(1, 10)
            if !c.applyHalfLength(len) { return "!applyHalfLength \(ks(len)) rejected" }
            m.halfLen = len
            return "halfLength \(ks(len))"
        } else if (k < 28) {
            c.tick(); return "tick"
        }
        var ms = genAdvance(rng)
        r.time.advance(ms)
        m.advance(ms)
        return "advance \(ks(ms))"
    }

    private func finishStep(_ rng: Prng, _ r: ControllerRig, _ m: Model, _ stopEarly: Bool, _ saveFails: Int, _ exitInHalftime: Bool, _ endInHalftime: Bool) -> String {
        var c = r.ctl
        if (m.lockedOn) {
            c.setLocked(false); m.setLocked(false)
            return "setLocked false"
        }
        if (rng.intIn(0, 2) == 0) {
            var ms = genAdvance(rng)
            r.time.advance(ms)
            m.advance(ms)
            return "advance \(ks(ms))"
        }
        switch m.state {
            case Id.playing:
                if (stopEarly) { c.onButton(); m.button(); return "button" }
                c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
            case Id.paused:
                if (stopEarly) { c.onStopTapped(); m.stopTap(); return "stopTap" }
                c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
            case Id.halftime:
                if (exitInHalftime) { c.onAppExit(); m.appExitInHalftime(); return "appExit" }
                if (endInHalftime) { c.onEndMatchConfirmed(); m.endMatch(); return "endMatch" }
                c.onButton(); m.button(); return "button"
            case Id.summary:
                c.onSummaryDone(); m.summaryDone(); return "summaryDone"
            case Id.saveMenu:
                if (!stopEarly && m.reason == EndReason.stopped) {
                    c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
                }
                return trySave(r, m, saveFails > 0)
            default:
                return "!unexpected state \(ks(m.state))"
        }
    }

    private func checkLaps(_ r: ControllerRig, _ m: Model) -> String? {
        var closed = r.rec.factsAtLapClose
        var p = m.period
        if m.laps.count != p { return "model laps \(ks(m.laps.count)) != Periods played \(ks(p))" }
        if closed.count != p { return "closedLaps \(ks(closed.count)) != Periods played \(ks(p))" }
        if r.rec.count("addLap") != p - 1 { return "addLap count \(ks(r.rec.count("addLap"))) != \(ks(p - 1))" }
        for i in 0..<p {
            var got = (closed[i]?.period, closed[i]?.stoppageSec)
            var want = m.laps[i]
            if (got.0 != i + 1 || got.0 != want.0 || got.1 != want.1) {
                return "lap \(ks(i)) is \(ks(got)), expected \(ks(want))"
            }
        }
        return nil
    }

    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            func fail(_ s: Int, _ op: String, _ msg: String) -> Void { return xfail("Property 7 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks(msg))") }
            var np = rng.intIn(1, 4)
            if !r.ctl.applyNumPeriods(np) { fail(0, "numPeriods \(ks(np))", "rejected in PreMatch") }
            m.numPeriods = np
            var hl = rng.intIn(1, 10)
            r.ctl.applyHalfLength(hl)
            m.halfLen = hl
            r.ctl.onButton()
            m.button()
            compare(r, m).let_ { fail(0, "start", $0) }
            var s = 1
            var steps = rng.intIn(0, STEPS)
            while (s <= steps) {
                var op = step(rng, r, m)
                if op.startsWith("!") { fail(s, op.substring(1), "step check") }
                compare(r, m).let_ { fail(s, op, $0) }
                s += 1
            }
            var stopEarly = rng.intIn(0, 3) == 0
            var saveFails = rng.intIn(0, 2)
            var exitInHalftime = rng.intIn(0, 3) == 0
            var endInHalftime = !exitInHalftime && rng.intIn(0, 3) == 0
            var limit = s + 200
            while (!m.saved) {
                if s > limit { fail(s, "finish", "Match not saved after 200 final steps") }
                var op2 = finishStep(rng, r, m, stopEarly, saveFails, exitInHalftime, endInHalftime)
                if op2 == "save fail=true" { saveFails -= 1
                if op2.startsWith("!") { fail(s, op2.substring(1), "step check") } }
                compare(r, m).let_ { fail(s, op2, $0) }
                s += 1
            }
            checkLaps(r, m).let_ { fail(s, "after save", $0) }
        }
    }

        func testLapsPerPeriodSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testLapsPerPeriodSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testLapsPerPeriodSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testLapsPerPeriodSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 30
private let STEPS = 50
private let SEED = 77000

