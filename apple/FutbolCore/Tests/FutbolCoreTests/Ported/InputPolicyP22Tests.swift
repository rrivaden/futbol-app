// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/InputPolicyP22Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Action = InputPolicy.Action
private typealias Id = MatchState.Id


// Port of garmin/test/InputPolicyP22Test.mc.
// Feature: futbol-activity-tracker, Property 22: Lock gating
//
// For any sequence of taps and swipes while `locked` is true, controller state, score and page
// index are unchanged. For any Physical Button press while locked in Playing or Paused, the
// transition is the same as unlocked.
// **Validates: Requirements 2.9, 7.4, 7.7**
//
// Part 1 (policy): random locked inputs give tap NONE, the same page and back consumed.
// Part 2 (controller twins): A locked gets buttons, taps, swipes, back, time and raw tap
// intents; B unlocked gets only the buttons and time. After every step A equals B and a model
// of the button transitions. The Garmin "full recorder call log" comparison is re-expressed as
// the lifecycle call log plus the last MatchFacts. The four Garmin watchdog splits (4 x 25
// seeds) are one Kotlin test over the same 100 seeds.
final class InputPolicyP22Tests: XCTestCase {


    /** Controller rig plus the per-view UI state the delegate keeps. */
    private final class Rig {
        var startMs: Int64!
        init(_ startMs: Int64) {
            self.startMs = startMs
        }
        convenience init(startMs: Int64) {
            self.init(startMs)
        }
        lazy var r = ControllerRig(startMs: startMs)
        lazy var ctl = r.ctl
        lazy var page = 0
        lazy var prompts = 0
        lazy var reminderDismissed = false
        lazy var exited = false

        func pageCount() -> Int { return { () in switch ctl.getState() {
            case Id.playing:
                return 2
            case Id.summary:
                return 1 + ctl.periodStats().count
            default:
                return 1
        } }() }

        func button() {
            if ctl.endHalfDue() { prompts += 1 }
            ctl.onButton()
        }

        func tap(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            switch InputPolicy.onTap(ctl.getState(), ctl.isLocked(), page, x, y, w, h, ctl.scoreEnabled()) {
                case Action.resume:
                    ctl.onResumeTapped()
                case Action.stop:
                    ctl.onStopTapped()
                case Action.goalHome:
                    ctl.onGoal(true)
                case Action.goalAway:
                    ctl.onGoal(false)
                case Action.dismissReminder:
                    reminderDismissed = true
                case Action.endHalf:
                    ctl.onEndHalfConfirmed()
                default:
                    break
            }
        }

        func swipe(_ dir: Int) {
            if (dir == InputPolicy.swipeRight) {
                back()
                return
            }
            page = InputPolicy.onSwipe(ctl.isLocked(), dir, page, pageCount())
        }

        func back() {
            if InputPolicy.onBack(ctl.isLocked(), ctl.getState()) { return }
            switch ctl.getState() {
                case Id.summary:
                    ctl.onSummaryDone()
                case Id.preMatch:
                    exited = true
                    ctl.onAppExit()
                default:
                    break
            }
        }

        func advance(_ ms: Int64) {
            r.time.advance(ms)
            ctl.tick()
        }
    }

    /** Reference model of the button transitions. */
    private final class Model {
        lazy var state = Id.playing
        lazy var period = 1

        func button() {
            switch state {
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    state = Id.playing
                    period += 1
                default:
                    break
            }
        }
    }

        func testLockGatingPolicy() {
        var states = [Id.preMatch, Id.playing, Id.paused, Id.halftime, Id.summary, Id.saveMenu]
        for itv in 0..<POLICY_ITERATIONS {
            var seed = SEED + 900000 + itv
            var rng = Prng(seed)
            var st = states[rng.intIn(0, states.count - 1)]
            var w = rng.intIn(1, 400)
            var h = rng.intIn(1, 400)
            var x = rng.intIn(-20, w + 20)
            var y = rng.intIn(-20, h + 20)
            var pageCount = rng.intIn(0, 6)
            var page = rng.intIn(0, pageCount + 1)
            var scoreOn = rng.bool()
            var dir = rng.intIn(0, 5)
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if a != Action.none { fail("seed \(ks(seed)): locked tap gave action \(ks(a))") }
            var p = InputPolicy.onSwipe(true, dir, page, pageCount)
            if p != page { fail("seed \(ks(seed)): locked swipe changed page to \(ks(p))") }
            if !InputPolicy.onBack(true, st) { fail("seed \(ks(seed)): locked back not consumed") }
        }
    }

    private func compare(_ a: Rig, _ b: Rig, _ m: Model) -> String? {
        var ca = a.ctl
        var cb = b.ctl
        if (ca.getState() != m.state || ca.getPeriod() != m.period) {
            return "A state/period \(ks(ca.getState()))/\(ks(ca.getPeriod())) != model \(ks(m.state))/\(ks(m.period))"
        }
        if (cb.getState() != m.state || cb.getPeriod() != m.period) {
            return "B state/period \(ks(cb.getState()))/\(ks(cb.getPeriod())) != model \(ks(m.state))/\(ks(m.period))"
        }
        if a.prompts != b.prompts || ca.endHalfDue() != cb.endHalfDue() { return "button prompt differs" }
        if !ca.isLocked() { return "A unlocked without a hold" }
        if ca.endReason() != cb.endReason() { return "endReason differs" }
        if (ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs() || ca.halftimeMs() != cb.halftimeMs()) {
            return "clock differs: A \(ks(ca.clockMs())) B \(ks(cb.clockMs()))"
        }
        if (ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore() || ca.scoreEnabled() != cb.scoreEnabled()) {
            return "score differs"
        }
        if a.page != b.page { return "page \(ks(a.page)) != \(ks(b.page))" }
        if a.reminderDismissed || a.exited { return "reminder dismissed / app exited" }
        if (a.r.alr.endOfHalfCount != b.r.alr.endOfHalfCount || a.r.alr.goalTickCount != b.r.alr.goalTickCount) {
            return "alerts differ"
        }
        var ga = a.r.gps
        var gb = b.r.gps
        if (ga.enabled != gb.enabled || ga.enableCalls != gb.enableCalls || ga.disableCalls != gb.disableCalls) {
            return "GPS differs"
        }
        var ra = a.r.rec
        var rb = b.r.rec
        if ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved ||
            ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs()
         { return "recorder status differs" }
        if ra.calls != rb.calls { return "recorder calls differ: A \(ks(ra.calls)) B \(ks(rb.calls))" }
        if ra.facts != rb.facts { return "facts differ: A \(ks(ra.facts)) B \(ks(rb.facts))" }
        return nil
    }

    private func prefix(_ rng: Prng, _ a: Rig, _ b: Rig, _ m: Model) {
        var rigs = [a, b]
        var scoreOn = rng.intIn(0, 3) != 0
        for rg in rigs {
            rg.ctl.applyScoreEnabled(scoreOn)
            rg.button() // kickoff
            rg.ctl.applyNumPeriods(4)
        }
        var n = rng.intIn(0, 8)
        for k in 0..<n {
            var op = rng.intIn(0, 4)
            var ms = rng.intIn(0, 120000).toLong()
            var home = rng.bool()
            for rg in rigs {
                var c = rg.ctl
                if (op == 0) {
                    c.onGoal(home)
                } else if (op == 1) {
                    c.onButton()
                } else if (op == 2 && c.getState() != Id.halftime && c.getPeriod() < 4) {
                    c.onEndHalfConfirmed()
                } else {
                    rg.advance(ms)
                }
            }
            if (op == 1) {
                m.button()
            } else if (op == 2 && m.state != Id.halftime && m.period < 4) {
                m.state = Id.halftime
            }
        }
        var startPage = rng.intIn(0, a.pageCount() - 1)
        a.page = startPage
        b.page = startPage
    }

    private func step(_ rng: Prng, _ a: Rig, _ b: Rig, _ m: Model, _ counts: inout [Int]) -> String {
        var k = rng.intIn(0, 19)
        if (k < 4) {
            a.button()
            b.button()
            m.button()
            counts[0] += 1
            return "button"
        } else if (k < 10) {
            var w = rng.intIn(200, 280)
            var h = rng.intIn(200, 280)
            var x = rng.intIn(0, w - 1)
            var y = rng.intIn(0, h - 1)
            var st = a.ctl.getState()
            if InputPolicy.onTap(st, false, a.page, x, y, w, h, a.ctl.scoreEnabled()) != Action.none { counts[1] += 1 }
            a.tap(x, y, w, h)
            return "tap (\(ks(x)),\(ks(y))) \(ks(w))x\(ks(h)) page \(ks(a.page)) state \(ks(st))"
        } else if (k < 14) {
            var dir = rng.intIn(0, 3)
            if (dir == InputPolicy.swipeUp || dir == InputPolicy.swipeDown) && a.pageCount() > 1 { counts[2] += 1 }
            a.swipe(dir)
            return "swipe \(ks(dir))"
        } else if (k < 15) {
            a.back()
            return "back"
        } else if (k < 17) {
            var r = rng.intIn(0, 3)
            switch r {
                case 0:
                    a.ctl.onResumeTapped()
                case 1:
                    a.ctl.onStopTapped()
                default:
                    a.ctl.onGoal(r == 2)
            }
            counts[3] += 1
            return "raw tap intent \(ks(r))"
        }
        var ms = (((rng.intIn(0, 3) == 0) ? rng.intIn(0, 1000) : rng.intIn(0, 30 * 60000))).toLong()
        a.advance(ms)
        b.advance(ms)
        return "advance \(ks(ms))"
    }

        func testLockGatingControllerTwins() {
        var counts = Array(repeating: 0, count: 4)
        var startStates = Array(repeating: 0, count: 3)
        for itv in 0..<ITERATIONS {
            var seed = SEED + itv
            var rng = Prng(seed)
            var t0 = rng.intIn(0, 1000000).toLong()
            var a = Rig(t0)
            var b = Rig(t0)
            var m = Model()
            prefix(rng, a, b, m)
            switch a.ctl.getState() {
                case Id.playing:
                    startStates[0] += 1
                case Id.paused:
                    startStates[1] += 1
                case Id.halftime:
                    startStates[2] += 1
                default:
                    break
            }
            a.ctl.setLocked(true)
            compare(a, b, m).let_ { fail("Property 22 failed: seed \(ks(seed)), step 0 (prefix + lock): \(ks($0))") }
            for s in 1...STEPS {
                var op = step(rng, a, b, m, &counts)
                compare(a, b, m).let_ { fail("Property 22 failed: seed \(ks(seed)), step \(ks(s)) (\(ks(op))): \(ks($0))") }
            }
        }
        assertTrue(
            counts.all { $0 > 0 } && startStates[0] > 0 && startStates[1] > 0,
            "Property 22: vacuous run (counts \(ks(counts.toList())), starts \(ks(startStates.toList())))",
        )
    }
}

// Hoisted from the Kotlin companion object.

private let POLICY_ITERATIONS = 300
private let ITERATIONS = 100
private let STEPS = 40
private let SEED = 220000

