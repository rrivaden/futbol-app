// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP10Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP10Test.mc.
// Feature: futbol-activity-tracker, Property 10: GPS enablement by state
//
// For any sequence, the fake GPS is enabled in Playing and Paused, disabled in Halftime and
// after Save, Discard or onAppExit. A reference model tracks state, Period, lock and the
// expected GPS flag; PreMatch GPS is the app's (simulated by a direct gps.enable()), and the
// controller must not touch $0..<kickoff. Summary/SaveMenu keep GPS on.
// Same seeds (100000 + iteration) and op table as the Garmin test.
// **Validates: Requirements 6.5, 6.6, 10.6**
final class MatchControllerP10Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var endedAtHt = false
        lazy var lockedOn = false
        lazy var gps = false

        func minNumPeriods() -> Int { return { () in switch state {
            case Id.playing, Id.paused, Id.summary, Id.saveMenu:
                return period
            case Id.halftime:
                return period + 1
            default:
                return 1
        } }() }

        func reset() {
            endedAtHt = false
            state = Id.preMatch
            period = 0
            lockedOn = false
        }

        func kickoff(_ p: Int) {
            state = Id.playing
            period = p
            lockedOn = false
            gps = true
        }

        func button(_ createOk: Bool) {
            switch state {
                case Id.preMatch:
                    if createOk { kickoff(1) }
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    state = Id.playing
                    period += 1
                    gps = true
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
                lockedOn = false
            }
        }

        func endHalf() {
            if state != Id.playing && state != Id.paused { return }
            if (period < numPeriods) {
                state = Id.halftime
                gps = false
            } else {
                state = Id.summary
                lockedOn = false
            }
        }

        func summaryDone() {
            if state == Id.summary { state = Id.saveMenu }
        }

        func endMatch() {
            if (state == Id.halftime) {
                state = Id.summary
                lockedOn = false
                endedAtHt = true
            }
        }

        func resumeChosen() {
            if (state == Id.saveMenu && endedAtHt) {
                state = Id.halftime
                endedAtHt = false
                if numPeriods <= period { numPeriods = period + 1 }
            } else if (state == Id.saveMenu) {
                state = Id.playing
            }
        }

        func finish(_ success: Bool) {
            if (state == Id.saveMenu && success) {
                gps = false
                reset()
            }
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
            gps = false
        }
    }



    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        var c = r.ctl
        if c.getState() != m.state { return "state \(ks(c.getState())) != model \(ks(m.state))" }
        if c.getPeriod() != m.period { return "period \(ks(c.getPeriod())) != model \(ks(m.period))" }
        if c.isLocked() != m.lockedOn { return "lockedOn \(ks(c.isLocked())) != model \(ks(m.lockedOn))" }
        var on = r.gps.enabled
        if (m.state == Id.playing || m.state == Id.paused) && !on { return "GPS state.contains(off) \(ks(m.state))" }
        if m.state == Id.halftime && on { return "GPS Halftime.contains(on)" }
        if on != m.gps { return "GPS \(ks(on)) != model \(ks(m.gps)) (state \(ks(m.state)))" }
        return nil
    }

    // Returns the op description, or an error prefixed with "!" when a step's own check fails.
    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 43)
        if (k >= 42) {
            var fromHalftime = m.state == Id.halftime
            c.onEndMatchConfirmed()
            m.endMatch()
            if fromHalftime && r.gps.enabled { return "!GPS on after End Match" }
            return "endMatch"
        } else if (k < 7) {
            var cFail = m.state == Id.preMatch && rng.intIn(0, 3) == 0
            r.rec.failCreate = cFail
            c.onButton()
            r.rec.failCreate = false
            m.button(!cFail)
            return "button createFail=\(ks(cFail))"
        } else if (k < 9) {
            c.onResumeTapped()
            m.resumeTap()
            return "resumeTap"
        } else if (k < 11) {
            c.onStopTapped()
            m.stopTap()
            return "stopTap"
        } else if (k < 13) {
            c.onEndHalfConfirmed()
            m.endHalf()
            return "endHalf"
        } else if (k < 15) {
            c.onSummaryDone()
            m.summaryDone()
            return "summaryDone"
        } else if (k < 18) {
            c.onResumeChosen()
            m.resumeChosen()
            return "resumeChosen"
        } else if (k < 20) {
            var sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            var sInMenu = m.state == Id.saveMenu
            var sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if sOk != (sInMenu && !sFail) { return "!save returned \(ks(sOk)) (fail \(ks(sFail)))" }
            if sOk && r.gps.enabled { return "!GPS on after successful save" }
            return "save fail=\(ks(sFail))"
        } else if (k < 22) {
            var dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            var dInMenu = m.state == Id.saveMenu
            var dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if dOk != (dInMenu && !dFail) { return "!discard returned \(ks(dOk)) (fail \(ks(dFail)))" }
            if dOk && r.gps.enabled { return "!GPS on after successful discard" }
            return "discard fail=\(ks(dFail))"
        } else if (k < 24) {
            var on = rng.bool()
            c.setLocked(on)
            m.setLocked(on)
            return "setLocked \(ks(on))"
        } else if (k < 25) {
            c.onGoal(rng.bool())
            return "goal"
        } else if (k < 26) {
            c.onUndoGoal()
            return "undo"
        } else if (k < 27) {
            var min = m.minNumPeriods()
            var v = rng.intIn(min, 4)
            if !c.applyNumPeriods(v) { return "!applyNumPeriods \(ks(v)) rejected (min \(ks(min)))" }
            m.numPeriods = v
            return "numPeriods \(ks(v))"
        } else if (k < 28) {
            var len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength \(ks(len))"
        } else if (k < 29) {
            var pos = rng.intIn(0, 4)
            c.applyPosition(pos)
            return "position \(ks(pos))"
        } else if (k < 30) {
            var sc = rng.bool()
            c.applyScoreEnabled(sc)
            return "scoreEnabled \(ks(sc))"
        } else if (k < 33) {
            c.tick()
            return "tick"
        } else if (k < 34 && m.state == Id.preMatch) {
            r.gps.enable()
            m.gps = true
            return "app PreMatch gps.enable"
        } else if (k == 34 && rng.intIn(0, 3) == 0) {
            c.onAppExit()
            m.appExit()
            if r.gps.enabled { return "!GPS on after onAppExit" }
            return "appExit"
        }
        var ms = rng.intIn(0, 600000)
        r.time.advance(ms.toLong())
        return "advance \(ks(ms))"
    }

    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            var np = rng.intIn(1, 4)
            if !r.ctl.applyNumPeriods(np) { fail("Property 10 failed: seed \(ks(seed)), step 0 (numPeriods \(ks(np))): PreMatch.contains(rejected)") }
            m.numPeriods = np
            r.ctl.applyHalfLength(rng.intIn(1, 60))
            compare(r, m).let_ { fail("Property 10 failed: seed \(ks(seed)), step 0 (initial): \(ks($0))") }
            for s in 1...STEPS {
                var op = step(rng, r, m)
                if op.startsWith("!") { fail("Property 10 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op.substring(1)))): step check") }
                compare(r, m).let_ { fail("Property 10 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks($0))") }
            }
        }
    }

        func testGpsEnablementSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testGpsEnablementSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testGpsEnablementSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testGpsEnablementSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 30
private let STEPS = 60
private let SEED = 100000

