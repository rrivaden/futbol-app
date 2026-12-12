// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP6Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP6Test.mc.
// Feature: futbol-activity-tracker, Property 6: End-of-half alert fires once per crossing
//
// Within one Period (including pauses), alerts.endOfHalf() is called exactly once if the clock
// reached L*60000 and never otherwise; a Half Length change above the current clock re-arms $0.
// The reference model counts the expected endOfHalf calls (alert raised on tick only); state,
// Period, clock, lock and endHalfDue must also agree. Same seeds and op table as the Garmin test.
// **Validates: Requirements 4.2, 8.5**
final class MatchControllerP6Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var reason: EndReason? = nil
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var lockedOn = false
        lazy var clockMs = Int64(0)
        lazy var running = false
        lazy var halfLen = 45
        lazy var fired = false
        lazy var expected = 0
        lazy var crossingStart = 0

        func arm() {
            fired = false
            crossingStart = expected
        }

        func kickoff(_ p: Int) {
            state = Id.playing
            reason = nil
            period = p
            clockMs = 0
            running = true
            arm()
        }

        func reset() {
            state = Id.preMatch
            reason = nil
            period = 0
            lockedOn = false
            clockMs = 0
            running = false
            arm()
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

        func setHalfLength(_ v: Int) {
            halfLen = v
            if v * Int64(60000) > clockMs { arm() }
        }

        func tick() {
            if (running && !fired && clockMs >= halfLen * Int64(60000)) {
                fired = true
                expected += 1
            }
        }

        func advance(_ ms: Int64) {
            if running { clockMs += ms }
        }
    }



    private func genAdvance(_ rng: Prng, _ m: Model) -> Int64 {
        var kind = rng.intIn(0, 3)
        if kind == 0 { return rng.intIn(0, 2000).toLong() }
        if kind == 1 { return rng.intIn(0, 30000).toLong() }
        var toBoundary = m.halfLen * Int64(60000) - m.clockMs + rng.intIn(-2000, 2000)
        return ((toBoundary > 0) ? toBoundary : rng.intIn(0, 2000).toLong())
    }

    private func genHalfLength(_ rng: Prng, _ m: Model) -> Int {
        var clockMin = (m.clockMs / 60000).toInt()
        var v = ((rng.bool()) ? clockMin + rng.intIn(1, 3) : rng.intIn(1, ((clockMin > 1) ? clockMin : 1)))
        return ((v > 60) ? 60 : v)
    }

    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        var c = r.ctl
        if (r.alr.endOfHalfCount != m.expected) {
            return "endOfHalfCount \(ks(r.alr.endOfHalfCount)) != model \(ks(m.expected)) " +
                "(clock \(ks(m.clockMs)), L \(ks(m.halfLen)), state \(ks(m.state)))"
        }
        if c.getState() != m.state { return "state \(ks(c.getState())) != model \(ks(m.state))" }
        if c.getPeriod() != m.period { return "period \(ks(c.getPeriod())) != model \(ks(m.period))" }
        if c.clockMs() != m.clockMs { return "clockMs \(ks(c.clockMs())) != model \(ks(m.clockMs))" }
        if c.isLocked() != m.lockedOn { return "locked \(ks(c.isLocked())) != model \(ks(m.lockedOn))" }
        var due = m.state == Id.playing && m.clockMs >= m.halfLen * Int64(60000)
        if (c.endHalfDue() != due) {
            return "endHalfDue \(ks(c.endHalfDue())) != model \(ks(due)) (clock \(ks(m.clockMs)), L \(ks(m.halfLen)))"
        }
        return nil
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var c = r.ctl
        var k = rng.intIn(0, 40)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 5) {
            c.onButton(); m.button(); return "button"
        } else if (k < 6) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 7) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 9) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 10) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 11) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 12) {
            var ok = ((rng.intIn(0, 1) == 0) ? c.onSaveChosen() : c.onDiscardConfirmed())
            var inMenu = m.state == Id.saveMenu
            m.finish(true)
            if ok != inMenu { return "!finish returned \(ks(ok)) (in SaveMenu \(ks(inMenu)))" }
            return "save/discard"
        } else if (k < 13) {
            var on = rng.bool()
            c.setLocked(on); m.setLocked(on)
            return "setLocked \(ks(on))"
        } else if (k < 17) {
            var v = genHalfLength(rng, m)
            if !c.applyHalfLength(v) { return "!applyHalfLength \(ks(v)) rejected" }
            m.setHalfLength(v)
            return "halfLength \(ks(v)) at clock \(ks(m.clockMs))"
        } else if (k < 29) {
            var before = r.alr.endOfHalfCount
            c.tick()
            m.tick()
            if (m.running && m.clockMs >= m.halfLen * Int64(60000) && r.alr.endOfHalfCount - m.crossingStart != 1) {
                return "!tick at clock \(ks(m.clockMs)) >= L \(ks(m.halfLen)): alerts self crossing " +
                    "\(ks(r.alr.endOfHalfCount - m.crossingStart))"
            }
            return "tick (alerts +\(ks(r.alr.endOfHalfCount - before)))"
        }
        var ms = genAdvance(rng, m)
        r.time.advance(ms)
        m.advance(ms)
        return "advance \(ks(ms))"
    }

    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
            var m = Model()
            var np = rng.intIn(1, 3)
            if !r.ctl.applyNumPeriods(np) { fail("Property 6 failed: seed \(ks(seed)), step 0: numPeriods \(ks(np)) rejected") }
            m.numPeriods = np
            var len = rng.intIn(1, 3)
            if !r.ctl.applyHalfLength(len) { fail("Property 6 failed: seed \(ks(seed)), step 0: halfLength \(ks(len)) rejected") }
            m.setHalfLength(len)
            for s in 1...STEPS {
                var op = step(rng, r, m)
                if op.startsWith("!") { fail("Property 6 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op.substring(1)))): step check") }
                compare(r, m).let_ { fail("Property 6 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks($0))") }
            }
        }
    }

        func testEndOfHalfAlertSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testEndOfHalfAlertSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testEndOfHalfAlertSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testEndOfHalfAlertSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 30
private let STEPS = 80
private let SEED = 66000

