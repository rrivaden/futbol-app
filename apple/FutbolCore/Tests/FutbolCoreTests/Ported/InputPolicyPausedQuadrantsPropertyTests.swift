// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/InputPolicyPausedQuadrantsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Action = InputPolicy.Action
private typealias Id = MatchState.Id


// Port of garmin/test/InputPolicyPausedQuadrantsPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 4: Paused quadrant layout (C5)
//
// For any screen size w, h in [100, 500], page, scoreOn and unlocked Paused tap (x, y):
//   (a) y >= h/2: END_HALF; (b) y < h/2 and x >= w/2: STOP.
// Twin rigs: END_HALF from a Paused tap, confirmed, leaves the controller exactly as! Match Menu
// End Half does (state, Period, end reason, recorder calls and facts, GPS); declined, nothing
// changes; a top-right STOP tap equals onStopTapped().
// **Validates: Requirements 2.7, 2.9, 3.8**
//
// Feature: match-clock-and-labels-fix, Property 5: Paused button, lock, hold and back; other
// states' taps. **Validates: Requirements 3.7**
//
// Twin iterations raised from the Garmin 40 to 100; the recorder call-log comparison also
// compares the last MatchFacts (re-expressed Garmin field calls).
final class InputPolicyPausedQuadrantsPropertyTests: XCTestCase {


    private lazy var tap = { [self] (page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Bool) in InputPolicy.onTap(Id.paused, false, page, x, y, w, h, scoreOn) }

    private func coord(_ rng: Prng, _ lo: Int, _ hi: Int) -> Int { return { () in switch rng.intIn(0, 3) {
        case 0:
            return lo
        case 1:
            return hi
        default:
            return rng.intIn(lo, hi)
    } }() }

    private lazy var desc = { [self] (page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Bool) in "onTap(PAUSED, false, \(ks(page)), \(ks(x)), \(ks(y)), \(ks(w)), \(ks(h)), \(ks(scoreOn)))" }

    private func refNonPaused(_ state: Id, _ page: Int, _ x: Int, _ w: Int, _ scoreOn: Bool) -> Action { return { () in switch state {
        case Id.playing:
            return ((scoreOn && page == 0) ? (((x < w / 2) ? Action.goalHome : Action.goalAway)) : Action.none)
        case Id.preMatch:
            return Action.dismissReminder
        default:
            return Action.none
    } }() }

    private func checkBoundaries(_ w: Int, _ h: Int) {
        var mx = w / 2
        var my = h / 2
        var cases = [
            (mx - 1, my - 1, Action.resume),
            (mx, my - 1, Action.stop),
            (0, my - 1, Action.resume),
            (w - 1, my - 1, Action.stop),
            (0, my, Action.endHalf),
            (mx - 1, my, Action.endHalf),
            (mx, my, Action.endHalf),
            (w - 1, my, Action.endHalf),
        ]
        for (x, y, e) in cases { assertEquals(e, tap(0, x, y, w, h, false), "Property 4: \(ks(desc(0, x, y, w, h, false)))") }
    }

    private final class QRig {

        var startMs: Int64!

        var numPeriods: Int!

        var halfLen: Int!

        init(_ startMs: Int64, _ numPeriods: Int, _ halfLen: Int) {

            self.startMs = startMs

            self.numPeriods = numPeriods

            self.halfLen = halfLen

            kotlinInit()
        }

        convenience init(startMs: Int64, numPeriods: Int, halfLen: Int) {

            self.init(startMs, numPeriods, halfLen)

        }
        lazy var r = ControllerRig(startMs: startMs)
        lazy var ctl = r.ctl

        func kotlinInit() {
            ctl.applyNumPeriods(numPeriods)
            ctl.applyHalfLength(halfLen)
        }

        func pass(_ ms: Int64) {
            r.time.advance(ms)
            ctl.tick()
        }

        func pausedTap(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ confirm: Bool) -> Action {
            var a = InputPolicy.onTap(ctl.getState(), ctl.isLocked(), 0, x, y, w, h, ctl.scoreEnabled())
            if (a == Action.resume) {
                ctl.onResumeTapped()
            } else if (a == Action.stop) {
                ctl.onStopTapped()
            } else if (a == Action.endHalf && confirm) {
                ctl.onEndHalfConfirmed()
            }
            return a
        }
    }

    private func toPaused(_ rng: Prng, _ rigs: [QRig]) {
        for rg in rigs { rg.ctl.onButton() }// kickoff
        var n = rng.intIn(0, 6)
        for k in 0..<n {
            var op = rng.intIn(0, 3)
            var ms = rng.intIn(0, 120000).toLong()
            var home = rng.bool()
            var hw = rng.intIn(0, 60000).toLong()
            for rg in rigs {
                var c = rg.ctl
                if (op == 0) {
                    rg.pass(ms)
                } else if (op == 1) {
                    c.onGoal(home)
                } else if (op == 2 && c.getState() == Id.playing) {
                    c.onButton()
                    rg.pass(ms)
                    c.onButton()
                } else if (op == 3 && !c.isLastPeriod()) {
                    c.onEndHalfConfirmed()
                    rg.pass(hw)
                    c.onButton()
                }
            }
        }
        var pw = rng.intIn(0, 30000).toLong()
        for rg in rigs {
            rg.ctl.onButton() // Paused
            rg.pass(pw)
        }
    }

    private func same(_ a: QRig, _ b: QRig) -> String? {
        var ca = a.ctl
        var cb = b.ctl
        if (ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod() || ca.endReason() != cb.endReason()) {
            return "state/period/reason \(ks(ca.getState()))/\(ks(ca.getPeriod()))/\(ks(ca.endReason())) != " +
                "\(ks(cb.getState()))/\(ks(cb.getPeriod()))/\(ks(cb.endReason()))"
        }
        if ca.clockMs() != cb.clockMs() || ca.summaryElapsedMs() != cb.summaryElapsedMs() { return "clock/elapsed differ" }
        var ga = a.r.gps
        var gb = b.r.gps
        if (ga.enabled != gb.enabled || ga.enableCalls != gb.enableCalls || ga.disableCalls != gb.disableCalls) {
            return "GPS differs"
        }
        if a.r.rec.calls != b.r.rec.calls { return "recorder log \(ks(a.r.rec.calls)) != \(ks(b.r.rec.calls))" }
        if a.r.rec.facts != b.r.rec.facts { return "facts \(ks(a.r.rec.facts)) != \(ks(b.r.rec.facts))" }
        return nil
    }

        func testPausedQuadrantsConcrete() {
        for (x, y, e) in [(60, 150, Action.endHalf), (200, 200, Action.endHalf), (180, 70, Action.stop)] {
            assertEquals(e, tap(0, x, y, 240, 240, false), "Property 4: \(ks(desc(0, x, y, 240, 240, false)))")
        }
    }

        func testPausedQuadrantBoundaries() {
        for (w, h) in [(240, 240), (218, 218), (241, 241), (176, 280), (280, 176)] { checkBoundaries(w, h) }
    }

        func testPausedQuadrantTwinRigs() {
        var halftime = 0
        var finished = 0
        for itv in 0..<TWIN_ITERATIONS {
            var seed = SEED_TWIN + itv
            var rng = Prng(seed)
            var t0 = rng.intIn(0, 100000).toLong()
            var np = rng.intIn(1, 4)
            var hl = rng.intIn(1, 5)
            var a = QRig(t0, np, hl) // Paused END_HALF tap, confirmed
            var b = QRig(t0, np, hl) // Match Menu End Half
            var c = QRig(t0, np, hl) // Paused END_HALF tap, declined
            var d = QRig(t0, np, hl) // untouched reference for c
            var e = QRig(t0, np, hl) // top-right STOP tap
            var f = QRig(t0, np, hl) // onStopTapped()
            toPaused(rng, [a, b, c, d, e, f])
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var x = rng.intIn(0, w - 1)
            var y = rng.intIn(h / 2, h - 1)
            var tag = "seed \(ks(seed)) (\(ks(x)),\(ks(y))) \(ks(w))x\(ks(h)) "
            var act = a.pausedTap(x, y, w, h, true)
            b.ctl.onEndHalfConfirmed()
            assertEquals(Action.endHalf, act, "Property 4: \(ks(tag))")
            assertNull(same(a, b), "Property 4: \(ks(tag))confirmed End half vs Match Menu")
            if (a.ctl.getState() == Id.halftime) {
                halftime += 1
            } else if (a.ctl.endReason() == MatchState.EndReason.finished) {
                finished += 1
            }
            c.pausedTap(x, y, w, h, false)
            assertNull(same(c, d), "Property 4: \(ks(tag))declined End half changed the controller")
            assertEquals(Id.paused, c.ctl.getState(), "Property 4: \(ks(tag))declined state")
            var sx = rng.intIn(w / 2, w - 1)
            var sy = rng.intIn(0, h / 2 - 1)
            act = e.pausedTap(sx, sy, w, h, true)
            f.ctl.onStopTapped()
            assertEquals(Action.stop, act, "Property 4: seed \(ks(seed)) top-right (\(ks(sx)),\(ks(sy)))")
            assertNull(same(e, f), "Property 4: seed \(ks(seed)) top-right vs onStopTapped")
            assertEquals(MatchState.EndReason.stopped, e.ctl.endReason())
            var ms = rng.intIn(1, 60000).toLong()
            a.pass(ms)
            b.pass(ms)
            e.pass(ms)
            f.pass(ms)
            assertNull(same(a, b) ?? same(e, f), "Property 4: \(ks(tag))after \(ks(ms)) ms")
        }
        assertTrue(halftime > 0 && finished > 0, "Property 4: vacuous twin run (halftime \(ks(halftime)), finished \(ks(finished)))")
    }

        func testPausedBottomHalfNotStopProperty() {
        for itv in 0..<ITERATIONS {
            var seed = SEED_BOTTOM + itv
            var rng = Prng(seed)
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, h / 2, h - 1)
            var a = tap(page, x, y, w, h, scoreOn)
            if a != Action.endHalf { fail("Property 4 failed: seed \(ks(seed)), \(ks(desc(page, x, y, w, h, scoreOn))) returned \(ks(a))") }
        }
    }

        func testPausedTopRightNotResumeProperty() {
        for itv in 0..<ITERATIONS {
            var seed = SEED_TOP_RIGHT + itv
            var rng = Prng(seed)
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, w / 2, w - 1)
            var y = coord(rng, 0, h / 2 - 1)
            var a = tap(page, x, y, w, h, scoreOn)
            if a != Action.stop { fail("Property 4 failed: seed \(ks(seed)), \(ks(desc(page, x, y, w, h, scoreOn))) returned \(ks(a))") }
        }
    }

        func testPausedTopLeftResumeConcrete() {
        for (x, y) in [(60, 70), (119, 119), (0, 0)] {
            assertEquals(Action.resume, tap(0, x, y, 240, 240, false), "Property 5: \(ks(desc(0, x, y, 240, 240, false)))")
        }
        assertTrue(InputPolicy.onBack(false, Id.paused) && InputPolicy.onBack(true, Id.paused), "Property 5: PAUSED.contains(onBack)")
    }

        func testPausedTopLeftResumeProperty() {
        for itv in 0..<ITERATIONS {
            var seed = SEED_TOP_LEFT + itv
            var rng = Prng(seed)
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w / 2 - 1)
            var y = coord(rng, 0, h / 2 - 1)
            var a = tap(page, x, y, w, h, scoreOn)
            if a != Action.resume { fail("Property 5 failed: seed \(ks(seed)), \(ks(desc(page, x, y, w, h, scoreOn))) returned \(ks(a))") }
        }
    }

        func testLockedTapsNoneProperty() {
        for itv in 0..<ITERATIONS {
            var seed = SEED_LOCKED + itv
            var rng = Prng(seed)
            var st = STATES[rng.intIn(0, STATES.count - 1)]
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, 0, h - 1)
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn)
            if a != Action.none { fail("Property 5 failed: seed \(ks(seed)), onTap(\(ks(st)), true, \(ks(page)), \(ks(x)), \(ks(y)), \(ks(w)), \(ks(h)), \(ks(scoreOn))) returned \(ks(a))") }
            var locked = rng.bool()
            if !InputPolicy.onBack(locked, Id.paused) { fail("Property 5 failed: seed \(ks(seed)), onBack(\(ks(locked)), PAUSED) false") }
        }
    }

        func testNonPausedTapsUnchangedProperty() {
        for itv in 0..<ITERATIONS {
            var seed = SEED_OTHER + itv
            var rng = Prng(seed)
            var st = NON_PAUSED[rng.intIn(0, NON_PAUSED.count - 1)]
            var w = rng.intIn(100, 500)
            var h = rng.intIn(100, 500)
            var page = rng.intIn(0, 3)
            var scoreOn = rng.bool()
            var x = coord(rng, 0, w - 1)
            var y = coord(rng, 0, h - 1)
            var a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn)
            var e = refNonPaused(st, page, x, w, scoreOn)
            if a != e { fail("Property 5 failed: seed \(ks(seed)), onTap(\(ks(st)), false, \(ks(page)), \(ks(x)), \(ks(y)), \(ks(w)), \(ks(h)), \(ks(scoreOn))) returned \(ks(a)), reference \(ks(e))") }
        }
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 300
private let SEED_BOTTOM = 22000
private let SEED_TOP_RIGHT = 23000
private let SEED_TOP_LEFT = 25000
private let SEED_LOCKED = 26000
private let SEED_OTHER = 27000
private let TWIN_ITERATIONS = 100
private let SEED_TWIN = 28000
private let STATES = [Id.preMatch, Id.playing, Id.paused, Id.halftime, Id.summary, Id.saveMenu]
private let NON_PAUSED = [Id.preMatch, Id.playing, Id.halftime, Id.summary, Id.saveMenu]

