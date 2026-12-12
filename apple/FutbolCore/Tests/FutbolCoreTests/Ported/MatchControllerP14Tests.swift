// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP14Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP14Test.mc.
// Feature: futbol-activity-tracker, Property 14: Number of Periods never below the current Period
//
// minNumPeriods() is k in Playing, Paused, Summary and SaveMenu, k+1 in Halftime and 1 in
// PreMatch; applyNumPeriods(v) is accepted iff max(1, min) <= v <= 4; no accepted value leaves
// numPeriods below the Period, and a new Period never starts above numPeriods.
// Same seeds and op table as the Garmin test.
// Re-expressed: the Garmin "exactly one setSessionFields call carrying v" is exactly one
// updateFacts call (no lifecycle call) whose facts carry numPeriods == v; "no recorder call"
// is no lifecycle call and no updateFacts call.
// **Validates: Requirements 8.5**
final class MatchControllerP14Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var endedAtHt = false

        func inSession() -> Bool { return state != Id.preMatch }

        func minNumPeriods() -> Int { return { () in switch state {
            case Id.playing, Id.paused, Id.summary, Id.saveMenu:
                return period
            case Id.halftime:
                return period + 1
            default:
                return 1
        } }() }

        func accepts(_ v: Int) -> Bool {
            var lo = maxOf(1, minNumPeriods())
            return v >= lo && v <= 4
        }

        func reset() {
            endedAtHt = false
            state = Id.preMatch
            period = 0
        }

        func button() -> Bool {
            switch state {
                case Id.preMatch:
                    state = Id.playing
                    period = 1
                    return true
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    state = Id.playing
                    period += 1
                    return true
                case Id.summary:
                    state = Id.saveMenu
                default:
                    break
            }
            return false
        }

        func resumeTap() {
            if state == Id.paused { state = Id.playing }
        }

        func stopTap() {
            if state == Id.paused { state = Id.summary }
        }

        func endHalf() {
            if state != Id.playing && state != Id.paused { return }
            state = ((period < numPeriods) ? Id.halftime : Id.summary)
        }

        func summaryDone() {
            if state == Id.summary { state = Id.saveMenu }
        }

        func endMatch() {
            if (state == Id.halftime) {
                state = Id.summary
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
            if state == Id.saveMenu && success { reset() }
        }

        func appExit() {
            if state != Id.preMatch { reset() }
        }
    }



    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        var c = r.ctl
        if c.getState() != m.state { return "state \(ks(c.getState())) != model \(ks(m.state))" }
        if c.getPeriod() != m.period { return "period \(ks(c.getPeriod())) != model \(ks(m.period))" }
        var np = r.settings.numPeriods()
        if np != m.numPeriods { return "numPeriods \(ks(np)) != model \(ks(m.numPeriods))" }
        if (c.minNumPeriods() != m.minNumPeriods()) {
            return "minNumPeriods \(ks(c.minNumPeriods())) != model \(ks(m.minNumPeriods())) " +
                "(state \(ks(m.state)), period \(ks(m.period)))"
        }
        if m.inSession() && m.state != Id.halftime && np < m.period { return "numPeriods \(ks(np)) < current Period \(ks(m.period))" }
        if m.state == Id.halftime && np < m.period + 1 { return "numPeriods \(ks(np)) < \(ks(m.period + 1)) in Halftime" }
        return nil
    }

    private func applyNp(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var v = rng.intIn(0, 5)
        var expect = m.accepts(v)
        var before = r.settings.numPeriods()
        var nCalls = r.rec.calls.count
        var nFacts = r.rec.updateFactsCount
        var ok = c.applyNumPeriods(v)
        var op = "applyNumPeriods \(ks(v)) (state \(ks(m.state)), period \(ks(m.period)))"
        if ok != expect { return "!\(ks(op)) returned \(ks(ok)), expected \(ks(expect))" }
        if (!ok) {
            if (r.settings.numPeriods() != before) {
                return "!\(ks(op)) rejected but numPeriods \(ks(before)) -> \(ks(r.settings.numPeriods()))"
            }
            if r.rec.calls.count != nCalls || r.rec.updateFactsCount != nFacts { return "!\(ks(op)) rejected but recorder was called" }
            return "\(ks(op)) rejected"
        }
        m.numPeriods = v
        if (m.inSession()) {
            if (r.rec.calls.count != nCalls || r.rec.updateFactsCount != nFacts + 1) {
                return "!\(ks(op)) Session.contains(accepted) without exactly one updateFacts"
            }
            if r.rec.facts?.numPeriods != v { return "!\(ks(op)) session fact numPeriods \(ks(r.rec.facts?.numPeriods))" }
        } else if (r.rec.calls.count != nCalls || r.rec.updateFactsCount != nFacts) {
            return "!\(ks(op)) accepted outside a Session but recorder was called"
        }
        return op
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 41)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 12) {
            return applyNp(rng, r, m)
        } else if (k < 19) {
            c.onButton()
            if (m.button() && m.period > m.numPeriods) {
                return "!button started Period \(ks(m.period)) above numPeriods \(ks(m.numPeriods))"
            }
            if (c.getPeriod() > r.settings.numPeriods()) {
                return "!button: Period \(ks(c.getPeriod())) above numPeriods \(ks(r.settings.numPeriods()))"
            }
            return "button"
        } else if (k < 21) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 23) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 27) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 29) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 32) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 33) {
            var sFail = rng.intIn(0, 2) == 0
            r.rec.failSave = sFail
            var sInMenu = m.state == Id.saveMenu
            var sOk = c.onSaveChosen()
            r.rec.failSave = false
            m.finish(!sFail)
            if sOk != (sInMenu && !sFail) { return "!save returned \(ks(sOk)) (fail \(ks(sFail)))" }
            return "save fail=\(ks(sFail))"
        } else if (k < 34) {
            var dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            var dInMenu = m.state == Id.saveMenu
            var dOk = c.onDiscardConfirmed()
            r.rec.failDiscard = false
            m.finish(!dFail)
            if dOk != (dInMenu && !dFail) { return "!discard returned \(ks(dOk)) (fail \(ks(dFail)))" }
            return "discard fail=\(ks(dFail))"
        } else if (k < 35) {
            var len = rng.intIn(1, 60)
            c.applyHalfLength(len)
            return "halfLength \(ks(len))"
        } else if (k < 37) {
            c.tick(); return "tick"
        } else if (k == 37 && rng.intIn(0, 3) == 0) {
            c.onAppExit(); m.appExit(); return "appExit"
        }
        var ms = rng.intIn(0, 10 * 60000)
        r.time.advance(ms.toLong())
        return "advance \(ks(ms))"
    }

    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            for s in 1...STEPS {
                var op = step(rng, r, m)
                if op.startsWith("!") { fail("Property 14 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op.substring(1)))): step check") }
                compare(r, m).let_ { fail("Property 14 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks($0))") }
            }
        }
    }

        func testNumPeriodsMinimumSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testNumPeriodsMinimumSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testNumPeriodsMinimumSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testNumPeriodsMinimumSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 25
private let STEPS = 60
private let SEED = 140000

