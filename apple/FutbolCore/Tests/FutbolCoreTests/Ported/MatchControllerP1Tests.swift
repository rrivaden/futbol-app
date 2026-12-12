// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP1Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP1Test.mc.
// Feature: futbol-activity-tracker, Property 1: State machine validity
//
// For any sequence of intents applied from PreMatch, the controller's state after each step is
// the target given by the state diagram if the intent is allowed; otherwise state, period,
// clock and recorder calls are unchanged. An independent reference model (state, Period,
// endReason, Match Clock, lock, Number of Periods, and with Knockout on Extra time and the
// Shootout's Kicks) is checked after every step. About a third of the seeds turn Knockout on
// and also draw Full-Time Decision / Shootout intents from Prng(seed + KO_OFFSET).
// Same seeds and op tables as the Garmin test. The Garmin "states visited" debug log is not ported.
// **Validates: Requirements 1.2, 2.1, 2.6, 2.7, 4.4, 4.7, 4.8, 6.1, 6.4, 6.10, 7.1, 7.7, 7.8;
// 2.8, 11.3 (extra-time-and-penalties)**
final class MatchControllerP1Tests: XCTestCase {
    private final class Rig {
        lazy var r = ControllerRig()
        lazy var time = r.time
        lazy var rec = r.rec
        lazy var settings = r.settings
        lazy var ctl = r.ctl

        lazy var rState = Id.preMatch
        lazy var rPeriod = 0
        lazy var rEnd: EndReason? = nil
        lazy var rLocked = false
        lazy var rNumPeriods = 2
        lazy var rClockAcc = Int64(0)
        lazy var rClockRunning = false
        lazy var rClockStart = Int64(0)
        lazy var rKnockout = false
        lazy var rEtPlayed = false
        lazy var rKicks: [Bool]? = nil

        func rClock() -> Int64 { return rClockAcc + (((rClockRunning) ? time.nowMs() - rClockStart : Int64(0))) }

        func rClockReset() {
            rClockAcc = 0
            rClockRunning = false
        }

        func rClockStartRun() {
            if (!rClockRunning) {
                rClockRunning = true
                rClockStart = time.nowMs()
            }
        }

        func rClockStop() {
            if (rClockRunning) {
                rClockAcc += time.nowMs() - rClockStart
                rClockRunning = false
            }
        }

        func rInPeriod() -> Bool { return rState == Id.playing || rState == Id.paused }

        func rToPreMatch() {
            rState = Id.preMatch
            rPeriod = 0
            rEnd = nil
            rLocked = false
            rClockReset()
            rEtPlayed = false
            rKicks = nil
        }

        func rToSummary(_ reason: EndReason) {
            rState = Id.summary
            rEnd = reason
            rLocked = false
        }

        func rNumPeriodsFrozen() -> Bool { return rEtPlayed || rState == Id.fullTime || rState == Id.shootout }

        func rMinNumPeriods() -> Int {
            if rInPeriod() || rState == Id.summary || rState == Id.saveMenu ||
                rState == Id.fullTime || rState == Id.shootout
             { return rPeriod }
            if rState == Id.halftime { return rPeriod + 1 }
            return 1
        }

        func rButton() -> Bool {
            switch rState {
                case Id.preMatch:
                    if (!rec.failCreate) {
                        rState = Id.playing
                        rPeriod = 1
                        rEnd = nil
                        rLocked = false
                        rClockReset()
                        rClockStartRun()
                        rEtPlayed = false
                        rKicks = nil
                    }
                    return true
                case Id.playing:
                    rState = Id.paused; return true
                case Id.paused:
                    rState = Id.playing; return true
                case Id.halftime:
                    rState = Id.playing
                    rPeriod += 1
                    rClockReset()
                    rClockStartRun()
                    return true
                case Id.summary:
                    rState = Id.saveMenu; return true
                default:
                    return false
            }
        }

        func rResumeTap() -> Bool {
            if rState != Id.paused || rLocked { return false }
            rState = Id.playing
            return true
        }

        func rStopTap() -> Bool {
            if rState != Id.paused || rLocked { return false }
            rToSummary(EndReason.stopped)
            return true
        }

        func rEndHalf() -> Bool {
            if !rInPeriod() { return false }
            rClockStop()
            if (rPeriod == rNumPeriods + 2 || (rPeriod == rNumPeriods && rKnockout)) {
                rState = Id.fullTime
            } else if (rPeriod < rNumPeriods || rPeriod == rNumPeriods + 1) {
                rState = Id.halftime
            } else {
                rToSummary(EndReason.finished)
            }
            return true
        }

        func rExtraTime() -> Bool {
            if rState != Id.fullTime || rPeriod != rNumPeriods { return false }
            rState = Id.halftime
            rEtPlayed = true
            return true
        }

        func rPenalties() -> Bool {
            if rState != Id.fullTime { return false }
            rState = Id.shootout
            rKicks = []
            return true
        }

        func rFullTimeEndMatch() -> Bool {
            if rState != Id.fullTime { return false }
            rToSummary(EndReason.finished)
            return true
        }

        func rKick(_ home: Bool) -> Bool {
            var kicksL = rKicks
            if rState != Id.shootout || rLocked || kicksL == nil { return false }
            if kicksL!.count(where: { $0 == home }) >= 30 { return false }
            rKicks!.add(home)
            return true
        }

        func rUndoKick() -> Bool {
            var kicksL = rKicks
            if rState != Id.shootout || kicksL == nil || kicksL!.isEmpty { return false }
            _ = rKicks!.removeAt(rKicks!.count - 1)
            return true
        }

        func rEndShootout() -> Bool {
            if rState != Id.shootout { return false }
            rToSummary(EndReason.endedAtShootout)
            return true
        }

        func rSummaryDone() -> Bool {
            if rState != Id.summary { return false }
            rState = Id.saveMenu
            return true
        }

        func rSaveOrDiscard(_ fails: Bool) -> Bool {
            if rState != Id.saveMenu { return false }
            if !fails { rToPreMatch() }
            return true
        }

        func rEndMatch() -> Bool {
            if rState == Id.fullTime { return rFullTimeEndMatch() }
            if rState != Id.halftime { return false }
            rToSummary(EndReason.endedAtHalftime)
            return true
        }

        func rResumeChosen() -> Bool {
            if rState != Id.saveMenu { return false }
            if (rEnd == EndReason.endedAtHalftime) {
                rState = Id.halftime
                rEnd = nil
                if !rEtPlayed && rNumPeriods <= rPeriod { rNumPeriods = rPeriod + 1 }
                return true
            }
            if (rEnd == EndReason.endedAtShootout) {
                rState = Id.shootout
                rEnd = nil
                return true
            }
            if rEnd == EndReason.finished { rClockStartRun() }
            rState = Id.playing
            rEnd = nil
            return true
        }

        func rGoal() -> Bool { return rInPeriod() && !rLocked }

        func rUndo() -> Bool { return rInPeriod() }

        func rSetLocked(_ on: Bool) {
            if on && !(rInPeriod() || rState == Id.halftime || rState == Id.shootout) { return }
            rLocked = on
        }

        func rAppExit() {
            if rState != Id.preMatch { rToPreMatch() }
        }
    }



    private func runRange(_ from: Int, _ to: Int) {
        for s in from..<to { runSeed(SEED_BASE + s, STEPS) }
    }

    private func runSeed(_ seed: Int, _ steps: Int) {
        var p = Prng(seed)
        var r = Rig()
        var ko = Prng(seed + KO_OFFSET)
        r.rKnockout = ko.intIn(0, 2) == 0
        if r.rKnockout { r.ctl.applyKnockout(true) }
        for step in 0..<steps {
            if (r.rKnockout && ko.intIn(0, 2) == 0) {
                stepKo(r, ko).let_ { fail("P1 seed=\(ks(seed)) step=\(ks(step)) (Knockout): \(ks($0))") }
            }
            r.rec.failCreate = p.intIn(0, 5) == 0
            r.rec.failSave = p.intIn(0, 3) == 0
            r.rec.failDiscard = p.intIn(0, 3) == 0
            var op = p.intIn(0, OP_COUNT - 1)
            var arg = p.intIn(0, 61)
            var flag = p.bool()
            step1(r, op, arg, flag, p).let_ {
                fail("P1 seed=\(ks(seed)) step=\(ks(step)) op=\(ks(NAMES[op])) arg=\(ks(arg)) flag=\(ks(flag)): \(ks($0))")
            }
        }
    }

    private func step1(_ r: Rig, _ op: Int, _ arg: Int, _ flag: Bool, _ p: Prng) -> String? {
        var c = r.ctl
        var before = snap(r)
        var acted = true
        var intent = true
        var err: String? = nil
        if (op <= 3) {
            acted = r.rButton(); c.onButton()
        } else if (op == 4) {
            acted = r.rResumeTap(); c.onResumeTapped()
        } else if (op == 5) {
            acted = r.rStopTap(); c.onStopTapped()
        } else if (op <= 7) {
            acted = r.rEndHalf(); c.onEndHalfConfirmed()
        } else if (op == 8) {
            acted = r.rSummaryDone(); c.onSummaryDone()
        } else if (op == 9) {
            var willFail = r.rec.failSave
                acted = r.rSaveOrDiscard(willFail)
                var res = c.onSaveChosen()
                if res != (acted && !willFail) { err = "onSaveChosen returned \(ks(res))" }
        } else if (op == 10) {
            var willFail = r.rec.failDiscard
                acted = r.rSaveOrDiscard(willFail)
                var res = c.onDiscardConfirmed()
                if res != (acted && !willFail) { err = "onDiscardConfirmed returned \(ks(res))" }
        } else if (op == 11) {
            acted = r.rResumeChosen(); c.onResumeChosen()
        } else if (op == 12) {
            acted = r.rGoal(); c.onGoal(flag)
        } else if (op == 13) {
            acted = r.rUndo(); c.onUndoGoal()
        } else if (op == 23) {
            acted = r.rEndMatch(); c.onEndMatchConfirmed()
        } else {
            intent = false
                if (op == 14) {
                    c.tick()
                } else if (op <= 16) {
                    r.time.advance(arg * Int64(10000))
                } else if (op == 17) {
                    r.rSetLocked(true)
                    c.setLocked(true)
                } else if (op == 18) {
                    r.rSetLocked(false)
                    c.setLocked(false)
                } else if (op == 19) {
                    var v = arg % 6
                    var expect = v >= 1 && v <= 4 && v >= r.rMinNumPeriods() && !r.rNumPeriodsFrozen()
                    var res = c.applyNumPeriods(v)
                    if res != expect { err = "applyNumPeriods(\(ks(v))) returned \(ks(res)), min \(ks(r.rMinNumPeriods()))" }
                    if expect { r.rNumPeriods = v }
                } else if (op == 20) {
                    c.applyHalfLength(arg)
                } else if (op == 21) {
                    c.applyScoreEnabled(flag)
                } else if (op == 22 && p.intIn(0, 2) == 0) {
                    r.rAppExit()
                    c.onAppExit()
                }
        }
        if err != nil { return err }
        compare(r).let_ { return $0 }
        if (intent && !acted) {
            var after = snap(r)
            var names = ["state", "period", "clock", "recorder calls"]
            for i in before.indices {
                if "\(ks(before[i]))" != "\(ks(after[i]))" { return "no-op changed \(ks(names[i])): \(ks(before[i])) -> \(ks(after[i]))" }
            }
        }
        return nil
    }

    private func snap(_ r: Rig) -> [Any] { return [r.ctl.getState(), r.ctl.getPeriod(), r.ctl.clockMs(), r.rec.calls.count] }

    private func compare(_ r: Rig) -> String? {
        var c = r.ctl
        if c.getState() != r.rState { return "state \(ks(c.getState())), expected \(ks(r.rState))" }
        if c.getPeriod() != r.rPeriod { return "period \(ks(c.getPeriod())), expected \(ks(r.rPeriod))" }
        if c.endReason() != r.rEnd { return "endReason \(ks(c.endReason())), expected \(ks(r.rEnd))" }
        if c.clockMs() != r.rClock() { return "clock \(ks(c.clockMs())), expected \(ks(r.rClock()))" }
        if c.isLocked() != r.rLocked { return "locked \(ks(c.isLocked())), expected \(ks(r.rLocked))" }
        if (r.settings.numPeriods() != r.rNumPeriods) {
            return "numPeriods \(ks(r.settings.numPeriods())), expected \(ks(r.rNumPeriods))"
        }
        var lenMin = ((r.rPeriod > r.rNumPeriods) ? r.settings.etLength() : r.settings.halfLength())
        var due = r.rState == Id.playing && r.rClock() >= lenMin * Int64(60000)
        if c.endHalfDue() != due { return "endHalfDue \(ks(c.endHalfDue())), expected \(ks(due))" }
        if (r.rKnockout) {
            if c.etPlayed() != r.rEtPlayed { return "etPlayed \(ks(c.etPlayed())), expected \(ks(r.rEtPlayed))" }
            var sh = c.shootout()
            var kicksL = r.rKicks
            if (sh == nil) != (kicksL == nil) { return "shootout \(ks(sh)), expected \(ks(kicksL))" }
            if (sh != nil && kicksL != nil) {
                var kh = kicksL!.count(where: { $0 })
                if (sh!.kicks(true) != kh || sh!.kicks(false) != kicksL!.count - kh) {
                    return "Kicks \(ks(sh!.kicks(true)))/\(ks(sh!.kicks(false))), expected \(ks(kh))/\(ks(kicksL!.count - kh))"
                }
            }
        }
        return nil
    }

    private func stepKo(_ r: Rig, _ ko: Prng) -> String? {
        var c = r.ctl
        var before = snap(r)
        var acted: Bool
        var op = ko.intIn(0, 7)
        var err: String? = nil
        if (op == 0) {
            acted = r.rExtraTime(); c.onExtraTimeChosen()
        } else if (op == 1) {
            acted = r.rPenalties(); c.onPenaltiesChosen()
        } else if (op <= 4) {
            var home = ko.bool()
                acted = r.rKick(home)
                c.onKick(home, ko.bool())
        } else if (op == 5) {
            acted = r.rUndoKick()
                var res = c.onUndoKick()
                if res != acted { err = "onUndoKick returned \(ks(res))" }
        } else if (op == 6) {
            acted = r.rEndShootout(); c.onEndShootoutConfirmed()
        } else {
            acted = r.rFullTimeEndMatch(); c.onFullTimeEndMatch()
        }
        if err == nil { err = compare(r) }
        if (err == nil && !acted) {
            var after = snap(r)
            for i in before.indices {
                if "\(ks(before[i]))" != "\(ks(after[i]))" {
                    err = "no-op changed snapshot field \(ks(i)): \(ks(before[i])) -> \(ks(after[i]))"
                    break
                }
            }
        }
        return err.let_ { "ko op \(ks(KO_NAMES[op])): \(ks($0))" }
    }

        func testStateMachineSeeds0to24() { runRange(0, 25) }

        func testStateMachineSeeds25to49() { runRange(25, 50) }

        func testStateMachineSeeds50to74() { runRange(50, 75) }

        func testStateMachineSeeds75to99() { runRange(75, 100) }
}

// Hoisted from the Kotlin companion object.

private let STEPS = 30
private let SEED_BASE = 1000
private let OP_COUNT = 24
private let KO_OFFSET = 500000
private let KO_NAMES = ["extraTime", "penalties", "kick", "kick", "kick", "undoKick", "endShootout",
    "fullTimeEndMatch"]
private let NAMES = ["button", "button", "button", "button", "resumeTap", "stopTap", "endHalf", "endHalf",
    "summaryDone", "save", "discard", "resumeChosen", "goal", "undo", "tick", "advance", "advance",
    "lockOn", "lockOff", "numPeriods", "halfLength", "scoreEnabled", "appExit", "endMatch"]

