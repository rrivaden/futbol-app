// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP9Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP9Test.mc.
// Feature: futbol-activity-tracker, Property 9: Kickoff resets
//
// For any transition Halftime->Playing (and the first kickoff), the Period increments by 1,
// clock, stoppage, playing time and halftime timer read 0, GPS is enabled and the Session
// timer started; a probe then checks the clock runs and the end-of-half alert is re-armed
// (none 1 ms before Half Length, exactly one at $0). Same seeds and op table as the Garmin test.
// **Validates: Requirements 4.7, 10.6**
final class MatchControllerP9Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var reason: EndReason? = nil
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var lockedOn = false
        lazy var endedAtHt = false

        func minNumPeriods() -> Int { return { () in switch state {
            case Id.playing, Id.paused, Id.summary, Id.saveMenu:
                return period
            case Id.halftime:
                return period + 1
            default:
                return 1
        } }() }

        func buttonIsKickoff() -> Bool { return state == Id.preMatch || state == Id.halftime }

        func reset() {
            endedAtHt = false
            state = Id.preMatch
            reason = nil
            period = 0
            lockedOn = false
        }

        func button() {
            switch state {
                case Id.preMatch:
                    state = Id.playing
                    period = 1
                    lockedOn = false
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    state = Id.playing
                    period += 1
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
                endedAtHt = true
            }
        }

        func resumeChosen() {
            if (state == Id.saveMenu && endedAtHt) {
                state = Id.halftime
                reason = nil
                endedAtHt = false
                if numPeriods <= period { numPeriods = period + 1 }
            } else if (state == Id.saveMenu) {
                state = Id.playing
                reason = nil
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
    }



    private func checkKickoff(_ r: ControllerRig, _ expectedPeriod: Int) -> String? {
        var c = r.ctl
        if c.getState() != Id.playing { return "state \(ks(c.getState())) != PLAYING" }
        if c.getPeriod() != expectedPeriod { return "period \(ks(c.getPeriod())) != \(ks(expectedPeriod))" }
        if c.clockMs() != Int64(0) { return "clockMs \(ks(c.clockMs())) != 0" }
        if c.stoppageMs() != Int64(0) { return "stoppageMs \(ks(c.stoppageMs())) != 0" }
        if c.periodPlayingMs() != Int64(0) { return "periodPlayingMs \(ks(c.periodPlayingMs())) != 0" }
        if c.halftimeMs() != Int64(0) { return "halftimeMs \(ks(c.halftimeMs())) != 0" }
        if !r.gps.enabled { return "GPS not enabled" }
        if !r.rec.started { return "Session timer not started" }
        return nil
    }

    private func probeAlert(_ r: ControllerRig) -> String? {
        var c = r.ctl
        var limit = r.settings.halfLength() * Int64(60000)
        var before = r.alr.endOfHalfCount
        r.time.advance(limit - 1)
        c.tick()
        if c.clockMs() != limit - 1 { return "clock not running: \(ks(c.clockMs())) != \(ks(limit - 1))" }
        if r.alr.endOfHalfCount != before { return "alert fired before Half Length" }
        r.time.advance(1)
        c.tick()
        if (r.alr.endOfHalfCount != before + 1) {
            return "alert not re-armed: \(ks(r.alr.endOfHalfCount - before)) alerts at crossing"
        }
        return nil
    }

    private func genAdvance(_ rng: Prng) -> Int64 {
        var kind = rng.intIn(0, 3)
        if kind == 0 { return rng.intIn(0, 1000).toLong() }
        if kind == 3 { return rng.intIn(0, 50 * 60000).toLong() }
        return rng.intIn(0, 10 * 60000).toLong()
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model, _ kicks: inout [Int]) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 10) {
            if (!m.buttonIsKickoff()) {
                c.onButton(); m.button(); return "button"
            }
            var fromHalftime = m.state == Id.halftime
            var expected = ((fromHalftime) ? m.period + 1 : 1)
            c.onButton()
            m.button()
            var op = ((fromHalftime) ? "kickoff halftime" : "kickoff prematch")
            checkKickoff(r, expected).let_ { return "!\(ks(op)): \(ks($0))" }
            if fromHalftime { kicks[0] += 1 }
            if (rng.intIn(0, 3) != 0) {
                probeAlert(r).let_ { return "!\(ks(op)) probe: \(ks($0))" }
                return "\(ks(op)) +probe"
            }
            return op
        } else if (k < 11) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 12) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 17) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 18) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 19) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 20) {
            var sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            return "save fail=\(ks(sFail))"
        } else if (k < 21) {
            var dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            return "discard fail=\(ks(dFail))"
        } else if (k < 23) {
            var on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked \(ks(on))"
        } else if (k < 24) {
            c.onGoal(rng.bool()); return "goal"
        } else if (k < 25) {
            var min = m.minNumPeriods()
            var v = rng.intIn(min, 4)
            if !c.applyNumPeriods(v) { return "!applyNumPeriods \(ks(v)) rejected (min \(ks(min)))" }
            m.numPeriods = v
            return "numPeriods \(ks(v))"
        } else if (k < 27) {
            var len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength \(ks(len))"
        } else if (k < 29) {
            c.tick(); return "tick"
        } else if (k < 31) {
            var over = r.settings.halfLength() * Int64(60000) + rng.intIn(0, 10 * 60000)
            r.time.advance(over)
            c.tick()
            return "overrun \(ks(over))"
        } else if (k == 31 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        var ms = genAdvance(rng)
        r.time.advance(ms)
        if rng.bool() { c.tick() }
        return "advance \(ks(ms))"
    }

    private func run(_ from: Int, _ count: Int) {
        var kicks = [0]
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            var np = rng.intIn(1, 4)
            if !r.ctl.applyNumPeriods(np) { fail("Property 9 failed: seed \(ks(seed)), step 0: numPeriods \(ks(np)) rejected") }
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            for s in 1...STEPS {
                var op = step(rng, r, m, &kicks)
                if op.startsWith("!") { fail("Property 9 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op.substring(1)))): kickoff check") }
                if (r.ctl.getState() != m.state) {
                    fail("Property 9 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): state \(ks(r.ctl.getState())) != model \(ks(m.state))")
                }
                if (r.ctl.getPeriod() != m.period) {
                    fail("Property 9 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): period \(ks(r.ctl.getPeriod())) != model \(ks(m.period))")
                }
            }
        }
        if kicks[0] == 0 { fail("Property 9: no Halftime seeds.contains(kickoff) \(ks(SEED + from))..\(ks(SEED + from + count - 1))") }
    }

        func testKickoffResetsSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testKickoffResetsSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testKickoffResetsSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testKickoffResetsSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 30
private let STEPS = 60
private let SEED = 99000

