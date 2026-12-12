// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP4Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP4Test.mc.
// Feature: futbol-activity-tracker, Property 4: Playing Time bounded by Match Clock and frozen while paused
//
// For any sequence and any Period, 0 <= periodPlayingMs <= clockMs, and between two steps where_
// the state is not Playing, periodPlayingMs and totalPlayingMs do not change (except when
// Save/Discard resets to PreMatch). clockMs, periodPlayingMs and totalPlayingMs equal an
// independent reference model; totalPlayingMs is the sum of periodStats().playingMs.
// Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.3, 4.6, 5.2**
final class MatchControllerP4Tests: XCTestCase {
    private final class Model {
        lazy var state = Id.preMatch
        lazy var period = 0
        lazy var numPeriods = 2
        lazy var lockedOn = false
        lazy var finished = false
        lazy var endedAtHt = false
        lazy var clockMs = Int64(0)
        lazy var clockRunning = false
        lazy var plays = [Int64]()

        func advance(_ ms: Int64) {
            if clockRunning { clockMs += ms }
            if state == Id.playing { plays[plays.count - 1] = plays[plays.count - 1] + ms }
        }

        func button() {
            switch state {
                case Id.preMatch:
                    period = 1
                    plays = [Int64(0)]
                    clockMs = 0
                    clockRunning = true
                    lockedOn = false
                    finished = false
                    state = Id.playing
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    period += 1
                    plays.add(Int64(0))
                    clockMs = 0
                    clockRunning = true
                    state = Id.playing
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
                finished = false
                lockedOn = false
                state = Id.summary
            }
        }

        func summaryDone() {
            if state == Id.summary { state = Id.saveMenu }
        }

        func endHalf() {
            if state != Id.playing && state != Id.paused { return }
            clockRunning = false
            if (period < numPeriods) {
                state = Id.halftime
            } else {
                finished = true
                lockedOn = false
                state = Id.summary
            }
        }

        func endMatchHt() {
            if (state == Id.halftime) {
                endedAtHt = true
                lockedOn = false
                state = Id.summary
            }
        }

        func resumeChosen() {
            if state != Id.saveMenu { return }
            if (endedAtHt) {
                endedAtHt = false
                if numPeriods <= period { numPeriods = period + 1 }
                state = Id.halftime
                return
            }
            if finished { clockRunning = true }
            finished = false
            state = Id.playing
        }

        func endMatch() {
            if state != Id.saveMenu { return }
            state = Id.preMatch
            period = 0
            plays = []
            clockMs = 0
            clockRunning = false
            lockedOn = false
            finished = false
            endedAtHt = false
        }

        func setLocked(_ on: Bool) {
            if on && state != Id.playing && state != Id.paused && state != Id.halftime { return }
            lockedOn = on
        }

        func applyNumPeriods(_ v: Int) {
            var min = 1
            if (state == Id.playing || state == Id.paused || state == Id.summary || state == Id.saveMenu) {
                min = period
            } else if (state == Id.halftime) {
                min = period + 1
            }
            if v >= min && v >= 1 && v <= 4 { numPeriods = v }
        }

        func periodPlayingMs() -> Int64 { return ((plays.isNotEmpty()) ? plays.last! : Int64(0)) }

        func totalPlayingMs() -> Int64? { return ((state == Id.preMatch) ? nil : plays.sum()) }
    }



    private func genAdvance(_ rng: Prng) -> Int {
        var k = rng.intIn(0, 3)
        if k == 0 { return 0 }
        if k == 1 { return rng.intIn(1, 5000) }
        return rng.intIn(0, 600000)
    }

    private func applyOp(_ rng: Prng, _ r: ControllerRig, _ m: Model) -> String {
        var k = rng.intIn(0, 16)
        var c = r.ctl
        switch k {
            case 16:
                c.onEndMatchConfirmed(); m.endMatchHt(); return "endMatch"
            case 0, 1, 2, 3:
                c.onButton(); m.button(); return "button"
            case 4:
                c.onResumeTapped(); m.resumeTap(); return "resumeTap"
            case 5:
                c.onStopTapped(); m.stopTap(); return "stopTap"
            case 6:
                c.onSummaryDone(); m.summaryDone(); return "summaryDone"
            case 7, 8:
                c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
            case 9:
                c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
            case 10:
                if (rng.bool()) {
                    c.onSaveChosen(); m.endMatch(); return "save"
                }
                c.onDiscardConfirmed(); m.endMatch(); return "discard"
            case 11:
                c.tick(); return "tick"
            case 12:
                var on = rng.bool()
                c.setLocked(on); m.setLocked(on)
                return "setLocked(\(ks(on)))"
            case 13:
                var hl = rng.intIn(1, 60)
                c.applyHalfLength(hl)
                return "applyHalfLength(\(ks(hl)))"
            case 14:
                var np = rng.intIn(0, 5)
                c.applyNumPeriods(np); m.applyNumPeriods(np)
                return "applyNumPeriods(\(ks(np)))"
            default:
                break
        }
        return "advance"
    }

    private func runRange(_ from: Int, _ count: Int) {
        for itv in from..<from + count { runOne(SEED + itv) }
    }

    private func runOne(_ seed: Int) {
        var rng = Prng(seed)
        var r = ControllerRig()
        var m = Model()
        var prevState = r.ctl.getState()
        var prevP = r.ctl.periodPlayingMs()
        var prevT = r.ctl.totalPlayingMs()
        for step in 0..<STEPS {
            var adv = genAdvance(rng).toLong()
            r.time.advance(adv)
            m.advance(adv)
            var op = "+\(ks(adv))ms " + applyOp(rng, r, m)
            func fail(_ msg: String) -> Void { return fail("Property 4 failed: seed \(ks(seed)), step \(ks(step)) (\(ks(op))): \(ks(msg))") }
            var st = r.ctl.getState()
            var c = r.ctl.clockMs()
            var p = r.ctl.periodPlayingMs()
            var t = r.ctl.totalPlayingMs()
            if st != m.state { fail("state \(ks(st)) != model \(ks(m.state))") }
            if p < 0 || p > c { fail("periodPlayingMs \(ks(p)) outside [0, clockMs \(ks(c))]") }
            if c != m.clockMs { fail("clockMs \(ks(c)) != model \(ks(m.clockMs))") }
            if p != m.periodPlayingMs() { fail("periodPlayingMs \(ks(p)) != model \(ks(m.periodPlayingMs()))") }
            if t != m.totalPlayingMs() { fail("totalPlayingMs \(ks(t)) != model \(ks(m.totalPlayingMs()))") }
            if (t != nil) {
                var sum = r.ctl.periodStats().sumOf { $0.playingMs }
                if sum != t { fail("totalPlayingMs \(ks(t)) != sum of periodStats \(ks(sum))") }
            }
            var matchEnded = st == Id.preMatch && prevState != Id.preMatch
            if (prevState != Id.playing && st != Id.playing && !matchEnded) {
                if p != prevP { fail("periodPlayingMs changed while not Playing: \(ks(prevP)) -> \(ks(p))") }
                if t != prevT { fail("totalPlayingMs changed while not Playing: \(ks(prevT)) -> \(ks(t))") }
            }
            prevState = st
            prevP = p
            prevT = t
        }
    }

        func testPlayingTimeBoundsSeeds0() { runRange(0, ITERATIONS_PER_TEST) }

        func testPlayingTimeBoundsSeeds1() { runRange(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testPlayingTimeBoundsSeeds2() { runRange(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testPlayingTimeBoundsSeeds3() { runRange(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testPlayingTimeBoundsSeeds4() { runRange(4 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 25
private let STEPS = 40
private let SEED = 4000

