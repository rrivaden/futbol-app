// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP2Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP2Test.mc.
// Feature: in-match-focus-loss-hardening, Property 1: Session timer runs for the whole Match
//
// The fake recorder is started exactly when a Session exists and the state is not Summary or
// SaveMenu: start() once at kickoff and at each Resume from the SaveMenu, stop() once at each
// Summary entry and in onAppExit(), and no start()/stop() anywhere else. No discard() unless
// Discard was confirmed. A reference model predicts the next state and the start/stop deltas
// of every step. Same seeds and op table as the Garmin test.
// **Validates: Requirements 2.13, 2.11, 2.1, 3.9 (in-match-focus-loss-hardening)**
final class MatchControllerP2Tests: XCTestCase {
    private final class Rig {
        lazy var r = ControllerRig()
        lazy var time = r.time
        lazy var rec = r.rec
        lazy var settings = r.settings
        lazy var ctl = r.ctl
        lazy var mState = Id.preMatch
        lazy var mPeriod = 0
        lazy var mLocked = false
        lazy var mDiscards = 0
        lazy var mEndedAtHt = false
        lazy var mKickoffTimerCalls = -1

        func inPeriod() -> Bool { return mState == Id.playing || mState == Id.paused }

        func toPreMatch() {
            mState = Id.preMatch
            mPeriod = 0
            mLocked = false
            mEndedAtHt = false
            mKickoffTimerCalls = -1
        }

        func timerExpected() -> Bool { return mState != Id.preMatch && mState != Id.summary && mState != Id.saveMenu }
    }



    private func pickOp(_ rng: Prng) -> Int {
        var k = rng.intIn(0, 26)
        if k == 26 { return 19 }
        if k >= 19 { return ((k <= 22) ? 0 : 4) }
        if k == 17 && rng.intIn(0, 4) != 0 { return 10 }
        return k
    }

    // Applies one op; returns the expected [startDelta, stopDelta].
    private func apply(_ r: Rig, _ op: Int, _ rng: Prng) -> [Int] {
        var s = r.mState
        var starts = 0
        var stops = 0
        switch op {
            case 0:
                switch s {
                    case Id.preMatch:
                        if (!r.rec.failCreate) {
                        r.mState = Id.playing
                        r.mPeriod = 1
                        r.mLocked = false
                        starts = 1
                    }
                    case Id.playing:
                        r.mState = Id.paused
                    case Id.paused:
                        r.mState = Id.playing
                    case Id.halftime:
                        r.mState = Id.playing
                        r.mPeriod += 1
                    case Id.summary:
                        r.mState = Id.saveMenu
                    default:
                        break
                }
                r.ctl.onButton()
            case 1:
                if s == Id.paused && !r.mLocked { r.mState = Id.playing }
                r.ctl.onResumeTapped()
            case 2:
                if (s == Id.paused && !r.mLocked) {
                    r.mState = Id.summary
                    r.mLocked = false
                    stops = 1
                }
                r.ctl.onStopTapped()
            case 3:
                if s == Id.summary { r.mState = Id.saveMenu }
                r.ctl.onSummaryDone()
            case 4:
                if (r.inPeriod()) {
                    if (r.mPeriod < r.settings.numPeriods()) {
                        r.mState = Id.halftime
                    } else {
                        r.mState = Id.summary
                        r.mLocked = false
                        stops = 1
                    }
                }
                r.ctl.onEndHalfConfirmed()
            case 5:
                if (s == Id.saveMenu) {
                    if (r.mEndedAtHt) {
                        r.mState = Id.halftime
                        r.mEndedAtHt = false
                    } else {
                        r.mState = Id.playing
                    }
                    starts = 1
                }
                r.ctl.onResumeChosen()
            case 6:
                if s == Id.saveMenu && !r.rec.failSave { r.toPreMatch() }
                r.ctl.onSaveChosen()
            case 7:
                if (s == Id.saveMenu) {
                    r.mDiscards += 1
                    if !r.rec.failDiscard { r.toPreMatch() }
                }
                r.ctl.onDiscardConfirmed()
            case 8:
                r.ctl.onGoal(rng.bool())
            case 9:
                r.ctl.onUndoGoal()
            case 10:
                r.ctl.tick()
            case 11:
                var on = rng.bool()
                if !on || s == Id.playing || s == Id.paused || s == Id.halftime { r.mLocked = on }
                r.ctl.setLocked(on)
            case 12:
                r.time.advance(rng.intIn(0, 180000).toLong())
            case 13:
                r.ctl.applyHalfLength(rng.intIn(0, 61))
            case 14:
                r.ctl.applyNumPeriods(rng.intIn(0, 5))
            case 15:
                r.ctl.applyPosition(rng.intIn(-1, 5))
            case 16:
                r.ctl.applyScoreEnabled(rng.bool())
            case 17:
                if (s != Id.preMatch) {
                    stops = 1
                    r.toPreMatch()
                }
                r.ctl.onAppExit()
            case 19:
                if (s == Id.halftime) {
                    r.mState = Id.summary
                    r.mLocked = false
                    r.mEndedAtHt = true
                    stops = 1
                }
                r.ctl.onEndMatchConfirmed()
            case 18:
                r.rec.failCreate = rng.intIn(0, 3) == 0
                r.rec.failSave = rng.intIn(0, 3) == 0
                r.rec.failDiscard = rng.intIn(0, 3) == 0
            default:
                break
        }
        return [starts, stops]
    }

    private func run(_ first: Int, _ count: Int) {
        for itv in first..<first + count {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = Rig()
            func fail(_ step: Int, _ op: String, _ msg: String) -> Void { return xfail("Property 1 failed: seed \(ks(seed)), step \(ks(step)) (\(ks(op))): \(ks(msg))") }
            if r.rec.started { fail(0, "initial", "recorder started in PreMatch") }
            for step in 1...STEPS {
                var op = pickOp(rng)
                var s0 = r.mState
                var opName = "\(ks(OP_NAMES[op])) in \(ks(s0))"
                var starts0 = r.rec.count("start")
                var stops0 = r.rec.count("stop")
                var exp = apply(r, op, rng)
                var dStart = r.rec.count("start") - starts0
                var dStop = r.rec.count("stop") - stops0
                var st = r.ctl.getState()
                if st != r.mState { fail(step, opName, "state \(ks(st)), model \(ks(r.mState))") }
                if (dStart != exp[0] || dStop != exp[1]) {
                    fail(step, opName, "start/stop calls +\(ks(dStart))/+\(ks(dStop)), expected +\(ks(exp[0]))/+\(ks(exp[1]))")
                }
                var timerCalls = r.rec.count("start") + r.rec.count("stop")
                if (s0 == Id.preMatch && st == Id.playing) {
                    r.mKickoffTimerCalls = timerCalls
                } else if (st == Id.summary || st == Id.preMatch) {
                    r.mKickoffTimerCalls = -1
                } else if (r.mKickoffTimerCalls >= 0 && timerCalls != r.mKickoffTimerCalls) {
                    fail(step, opName, "start/stop logged between kickoff and the first Summary entry")
                }
                if r.rec.started != r.timerExpected() { fail(step, opName, "recorder started=\(ks(r.rec.started)) in \(ks(st))") }
                var discards = r.rec.count("discard")
                if discards != r.mDiscards { fail(step, opName, "discard calls \(ks(discards)), confirmed \(ks(r.mDiscards))") }
            }
        }
    }

        func testRecorderMirrorsStateA() { run(0, ITER_PER_TEST) }

        func testRecorderMirrorsStateB() { run(ITER_PER_TEST, ITER_PER_TEST) }

        func testRecorderMirrorsStateC() { run(2 * ITER_PER_TEST, ITER_PER_TEST) }

        func testRecorderMirrorsStateD() { run(3 * ITER_PER_TEST, ITER_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let SEED = 20020
private let STEPS = 60
private let ITER_PER_TEST = 30
private let OP_NAMES = ["button", "resumeTap", "stopTap", "summaryDone", "endHalf", "resume",
    "save", "discard", "goal", "undo", "tick", "setLocked", "advance", "applyHalfLength",
    "applyNumPeriods", "applyPosition", "applyScoreEnabled", "appExit", "failFlags", "endMatch"]

