// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP3Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP3Test.mc.
// Feature: futbol-activity-tracker, Property 3: Match Clock independence from pauses
//
// While a Period is in progress (Playing, Paused, or Summary/SaveMenu with STOPPED) the Match
// Clock advances by exactly the elapsed fake time; in Halftime and Summary/SaveMenu with
// FINISHED or ENDED_AT_HALFTIME $0 does not advance. A reference model tracks state, Period,
// endReason, lock and the expected clock. Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.2, 4.6, 4.10, 6.7**
final class MatchControllerP3Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var reason: EndReason? = nil
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var lockedOn = false
        lazy var clockMs = Int64(0)
        lazy var running = false

        func inProgress() -> Bool { return state == Id.playing || state == Id.paused ||
            ((state == Id.summary || state == Id.saveMenu) && reason == EndReason.stopped) }

        func frozen() -> Bool { return state == Id.halftime ||
            ((state == Id.summary || state == Id.saveMenu) &&
                (reason == EndReason.finished || reason == EndReason.endedAtHalftime)) }

        func minNumPeriods() -> Int { return { () in switch state {
            case Id.playing, Id.paused, Id.summary, Id.saveMenu:
                return period
            case Id.halftime:
                return period + 1
            default:
                return 1
        } }() }

        func kickoff(_ p: Int) {
            state = Id.playing
            reason = nil
            period = p
            clockMs = 0
            running = true
        }

        func reset() {
            state = Id.preMatch
            reason = nil
            period = 0
            lockedOn = false
            clockMs = 0
            running = false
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
            if state != Id.playing && state != Id.paused { return }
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

        func finish(_ success: Bool) {
            if state == Id.saveMenu && success { reset() }
        }

        func setLocked(_ on: Bool) {
            if (!on) {
                lockedOn = false
            } else if (state == Id.playing || state == Id.paused || state == Id.halftime) {
                lockedOn = true
            }
        }

        func appExit() {
            if state != Id.preMatch { reset() }
        }

        func advance(_ ms: Int64) {
            if running { clockMs += ms }
        }
    }



    private func genAdvance(_ rng: Prng) -> Int {
        var kind = rng.intIn(0, 3)
        if kind == 0 { return rng.intIn(0, 1000) }
        if kind == 3 { return rng.intIn(0, 50 * 60000) }
        return rng.intIn(0, 10 * 60000)
    }

    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        var c = r.ctl
        if c.getState() != m.state { return "state \(ks(c.getState())) != model \(ks(m.state))" }
        if ((m.state == Id.summary || m.state == Id.saveMenu) && c.endReason() != m.reason) {
            return "endReason \(ks(c.endReason())) != model \(ks(m.reason))"
        }
        if c.getPeriod() != m.period { return "period \(ks(c.getPeriod())) != model \(ks(m.period))" }
        if c.isLocked() != m.lockedOn { return "lockedOn \(ks(c.isLocked())) != model \(ks(m.lockedOn))" }
        if c.clockMs() != m.clockMs { return "clockMs \(ks(c.clockMs())) != model \(ks(m.clockMs))" }
        return nil
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 7) {
            c.onButton(); m.button(); return "button"
        } else if (k < 9) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 11) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 19) {
            var sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            var sInMenu = m.state == Id.saveMenu
            var sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if sOk != (sInMenu && !sFail) { return "!save returned \(ks(sOk)) (fail \(ks(sFail)))" }
            return "save fail=\(ks(sFail))"
        } else if (k < 20) {
            var dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            var dInMenu = m.state == Id.saveMenu
            var dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if dOk != (dInMenu && !dFail) { return "!discard returned \(ks(dOk)) (fail \(ks(dFail)))" }
            return "discard fail=\(ks(dFail))"
        } else if (k < 22) {
            var on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked \(ks(on))"
        } else if (k < 23) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 24) {
            var min = m.minNumPeriods()
            var v = rng.intIn(min, 4)
            if !c.applyNumPeriods(v) { return "!applyNumPeriods \(ks(v)) rejected (min \(ks(min)))" }
            m.numPeriods = v
            return "numPeriods \(ks(v))"
        } else if (k < 25) {
            var len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength \(ks(len))"
        } else if (k < 27) {
            c.tick(); return "tick"
        } else if (k == 27 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        var ms = genAdvance(rng).toLong()
        var before = c.clockMs()
        r.time.advance(ms)
        m.advance(ms)
        var delta = c.clockMs() - before
        if m.inProgress() && delta != ms { return "!advance \(ks(ms)) in progress (state \(ks(m.state))): clock delta \(ks(delta))" }
        if m.frozen() && delta != Int64(0) { return "!advance \(ks(ms)) frozen (state \(ks(m.state))): clock delta \(ks(delta))" }
        return "advance \(ks(ms))"
    }

    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            var np = rng.intIn(1, 4)
            if !r.ctl.applyNumPeriods(np) { fail("Property 3 failed: seed \(ks(seed)), step 0 (numPeriods \(ks(np))): PreMatch.contains(rejected)") }
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            for s in 1...STEPS {
                var op = step(rng, r, m)
                if op.startsWith("!") { fail("Property 3 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op.substring(1)))): step check") }
                compare(r, m).let_ { fail("Property 3 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks($0))") }
            }
        }
    }

        func testClockIndependenceSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testClockIndependenceSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testClockIndependenceSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testClockIndependenceSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 30
private let STEPS = 60
private let SEED = 33000

