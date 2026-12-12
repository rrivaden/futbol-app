// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerElapsedPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerElapsedPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 6: Elapsed frozen after Stop (C6)
// Feature: match-clock-and-labels-fix, Property 7: Elapsed for other end reasons and states
// **Validates: Requirements 2.8, 3.3, 3.4, 3.8**
//
// Property 6: for any Match reaching Paused through a random prefix, after onStopTapped()
// summaryElapsedMs() equals the elapsed time read at the Stop through ticks and onSummaryDone();
// after Resume $0 equals the live snapshot again. Property 7: elapsed stays frozen after every
// other end reason; Resume continues the clock / halftime timer; the recorder log equals the
// reference. About a third of the iterations turn Knockout on (separate Prng(seed + KO_OFFSET)).
//
// Re-expressed: the reference log keeps the Garmin names, and the field calls
// (setLapFields, setSessionFields, setKnockoutFields) are filtered out before comparing with
// the Kotlin lifecycle log. Iterations raised from 60 to 100 (Property 6) and from 2 x 30 to
// 100 (Property 7, one test).
final class MatchControllerElapsedPropertyTests: XCTestCase {


    private final class ElRig {


        var numPeriods: Int!


        var halfLen: Int!


        init(_ numPeriods: Int, _ halfLen: Int) {


            self.numPeriods = numPeriods


            self.halfLen = halfLen


            kotlinInit()
        }


        convenience init(numPeriods: Int, halfLen: Int) {


            self.init(numPeriods, halfLen)


        }
        lazy var r = ControllerRig()
        lazy var ctl = r.ctl
        lazy var rec = r.rec

        func kotlinInit() {
            ctl.applyNumPeriods(numPeriods)
            ctl.applyHalfLength(halfLen)
        }

        func pass(_ ms: Int64) {
            r.time.advance(ms)
            ctl.tick()
        }
    }

    // ---- Property 6 -----------------------------------------------------------

    private func toPaused(_ rng: Prng, _ r: ElRig, _ ko: Bool, _ errs: inout [String]) -> String {
        var log = StringBuilder("kickoff")
        r.ctl.onButton()
        for i in 0..<P6_PREFIX_STEPS {
            var k = rng.intIn(0, 3)
            if (k == 0) {
                var ms = rng.intIn(0, 120000)
                r.pass(ms.toLong())
                log.append(" w\(ks(ms))")
            } else if (k == 1) {
                r.ctl.onButton()
                r.pass(rng.intIn(0, 30000).toLong())
                r.ctl.onButton()
                log.append(" pause/resume")
            } else if (k == 2) {
                r.ctl.onGoal(rng.bool())
                log.append(" goal")
            } else if (r.ctl.getPeriod() < r.ctl.numPeriods() || (ko && r.ctl.getPeriod() == r.ctl.numPeriods() + 1)) {
                r.ctl.onEndHalfConfirmed()
                r.pass(rng.intIn(0, 60000).toLong())
                r.ctl.onButton()
                log.append(" endHalf/kickoff")
            } else if (ko) {
                log.append(fullTime(rng, r, &errs))
            }
        }
        if r.ctl.getState() == Id.playing { r.ctl.onButton() }
        var pw = rng.intIn(0, 30000)
        r.pass(pw.toLong())
        log.append(" pause w\(ks(pw))")
        return log.description
    }

    private func fullTime(_ rng: Prng, _ r: ElRig, _ errs: inout [String]) -> String {
        var p = r.ctl.getPeriod()
        var n = r.ctl.numPeriods()
        r.ctl.onEndHalfConfirmed()
        if (r.ctl.getState() != Id.fullTime || r.ctl.getPeriod() != p) {
            errs.add("End half at p \(ks(p)) (n \(ks(n))) gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected FULL_TIME")
            return " endHalf/BAD"
        }
        r.pass(rng.intIn(0, 60000).toLong())
        if (p == n && rng.bool()) {
            r.ctl.onExtraTimeChosen()
            if (r.ctl.getState() != Id.halftime || r.ctl.getPeriod() != p) {
                errs.add("Extra time gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected HALFTIME p \(ks(p))")
                return " endHalf/fullTime/et/BAD"
            }
            r.pass(rng.intIn(0, 60000).toLong())
            r.ctl.onButton()
            if (r.ctl.getState() != Id.playing || r.ctl.getPeriod() != p + 1) {
                errs.add("ET kickoff gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected PLAYING p \(ks(p + 1))")
            }
            return " endHalf/fullTime/et/kickoff"
        }
        r.ctl.onEndMatchConfirmed()
        if (r.ctl.getState() != Id.summary || r.ctl.endReason() != EndReason.finished) {
            errs.add("End FULL_TIME.contains(match) gave state \(ks(r.ctl.getState())) reason \(ks(r.ctl.endReason()))")
            return " endHalf/fullTime/endMatch/BAD"
        }
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        if (r.ctl.getState() != Id.playing || r.ctl.getPeriod() != p) {
            errs.add("Resume after FULL_TIME End match gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected PLAYING p \(ks(p))")
        }
        return " endHalf/fullTime/endMatch/resume"
    }

        func testElapsedFrozenAfterStopConcrete() {
        var r = ElRig(2, 45)
        r.ctl.onButton()
        r.pass(1864000) // 31:04
        r.ctl.onButton()
        r.ctl.onStopTapped()
        var atStop = r.rec.elapsedMs()
        r.pass(20000)
        assertEquals(Id.summary, r.ctl.getState())
        assertEquals(atStop, r.ctl.summaryElapsedMs(), "Property 6: Stop at \(ks(atStop)) ms, 20 s later")
    }

        func testElapsedFrozenAfterStopProperty() {
        var ftIters = 0
        for itv in 0..<P6_ITERATIONS {
            var seed = P6_SEED + itv
            var rng = Prng(seed)
            var r = ElRig(rng.intIn(2, 4), rng.intIn(1, 5))
            var ko = Prng(seed + KO_OFFSET).intIn(0, 2) == 0
            if ko { r.ctl.applyKnockout(true) }
            var errs = [String]()
            var log = (((ko) ? "ko " : "")) + toPaused(rng, r, ko, &errs)
            if errs.isNotEmpty() { fail("Property 6 failed: seed \(ks(seed)) [\(ks(log))]: \(ks(errs[0]))") }
            if r.ctl.getState() != Id.paused { fail("Property 6 failed: seed \(ks(seed)) [\(ks(log))]: prefix ended in \(ks(r.ctl.getState()))") }
            r.ctl.onStopTapped()
            var atStop = r.rec.elapsedMs()
            log += " stop@\(ks(atStop))"
            var doneAt = rng.intIn(0, P6_AFTER_STEPS - 1)
            for s in 0..<P6_AFTER_STEPS {
                if (s == doneAt) {
                    r.ctl.onSummaryDone()
                    log += " done"
                }
                var ms = rng.intIn(1, 60000)
                r.pass(ms.toLong())
                log += " w\(ks(ms))"
                var got = r.ctl.summaryElapsedMs()
                if got != atStop { fail("Property 6 failed: seed \(ks(seed)) [\(ks(log))]: state \(ks(r.ctl.getState())) summaryElapsedMs \(ks(got)), expected \(ks(atStop))") }
            }
            if log.contains("fullTime") { ftIters += 1 }
            r.ctl.onResumeChosen()
            r.pass(rng.intIn(1, 10000).toLong())
            var live = r.ctl.snapshot().elapsedTimeMs
            if (r.ctl.getState() != Id.playing || r.ctl.summaryElapsedMs() != live) {
                fail("Property 6 failed: seed \(ks(seed)) [\(ks(log))]: after Resume state \(ks(r.ctl.getState())) summaryElapsedMs \(ks(r.ctl.summaryElapsedMs())), expected live \(ks(live))")
            }
        }
        assertTrue(ftIters > 0, "Property 6: no iteration went through FULL_TIME")
    }

    // ---- Property 7 -----------------------------------------------------------

    private lazy var live = { [self] (r: ElRig) in r.ctl.summaryElapsedMs() == r.ctl.snapshot().elapsedTimeMs }

    private func endHalf(_ r: ElRig, _ exp: inout [String]) {
        r.ctl.onEndHalfConfirmed()
        exp.add("setLapFields")
        if r.ctl.getState() == Id.summary { exp.add("stop") }
    }

    private func kickoffNext(_ r: ElRig, _ exp: inout [String]) {
        r.ctl.onButton()
        exp.addAll(["setLapFields", "addLap"])
    }

    private func step(_ rng: Prng, _ r: ElRig, _ exp: inout [String], _ maxPeriod: Int) -> String {
        var st = r.ctl.getState()
        var k = rng.intIn(0, 3)
        if k == 0 { return "w" }
        if (st == Id.halftime) {
            kickoffNext(r, &exp)
            return "kickoff"
        }
        if (k == 1) {
            r.ctl.onButton()
            return ((st == Id.playing) ? "pause" : "resume")
        }
        if (k == 2) {
            r.ctl.onGoal(rng.bool())
            exp.add("setSessionFields")
            return "goal"
        }
        if (r.ctl.getPeriod() < maxPeriod) {
            endHalf(r, &exp)
            return "endHalf"
        }
        return "w"
    }

    private func finish(_ rng: Prng, _ r: ElRig, _ exp: inout [String], _ want: Int, _ held: inout [Int64]) -> Int {
        var kind = want
        var st = r.ctl.getState()
        if kind == K_ENDED_AT_HALFTIME && st != Id.halftime && r.ctl.getPeriod() >= r.ctl.numPeriods() { kind = K_FINISHED }
        if (kind == K_FINISHED) {
            while (r.ctl.getPeriod() < r.ctl.numPeriods() || r.ctl.getState() == Id.halftime) {
                if r.ctl.getState() == Id.halftime { kickoffNext(r, &exp) } else { endHalf(r, &exp) }
                r.pass(rng.intIn(0, 90000).toLong())
            }
            if (r.ctl.getState() == Id.playing && rng.bool()) {
                r.ctl.onButton()
                r.pass(rng.intIn(0, 30000).toLong())
            }
            endHalf(r, &exp)
        } else if (kind == K_ENDED_AT_HALFTIME) {
            if st != Id.halftime { endHalf(r, &exp) }
            r.pass(rng.intIn(0, 300000).toLong())
            held[0] = r.ctl.halftimeMs()
            r.ctl.onEndMatchConfirmed()
            exp.add("stop")
        } else {
            if (st == Id.halftime) {
                kickoffNext(r, &exp)
                st = Id.playing
            }
            if st == Id.playing { r.ctl.onButton() }
            r.ctl.onStopTapped()
            exp.add("stop")
        }
        return kind
    }

    private func endHalfKo(_ r: ElRig, _ exp: inout [String], _ errs: inout [String]) {
        var p = r.ctl.getPeriod()
        var n = r.ctl.numPeriods()
        endHalf(r, &exp)
        var want = ((p == n || p == n + 2) ? Id.fullTime : Id.halftime)
        if (r.ctl.getState() != want || r.ctl.getPeriod() != p) {
            errs.add("End half at p \(ks(p)) (n \(ks(n))) gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected \(ks(want))")
        }
    }

    private func extraTime(_ r: ElRig, _ exp: inout [String], _ errs: inout [String]) {
        var p = r.ctl.getPeriod()
        r.ctl.onExtraTimeChosen()
        exp.add("setKnockoutFields")
        if (r.ctl.getState() != Id.halftime || r.ctl.getPeriod() != p) {
            errs.add("Extra time gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected HALFTIME p \(ks(p))")
        }
    }

    private func kickoffKo(_ r: ElRig, _ exp: inout [String], _ errs: inout [String]) {
        var p = r.ctl.getPeriod()
        kickoffNext(r, &exp)
        if (r.ctl.getState() != Id.playing || r.ctl.getPeriod() != p + 1) {
            errs.add("kickoff gave state \(ks(r.ctl.getState())) p \(ks(r.ctl.getPeriod())), expected PLAYING p \(ks(p + 1))")
        }
    }

    private func stepKo(_ rng: Prng, _ r: ElRig, _ exp: inout [String], _ errs: inout [String]) -> String {
        var st = r.ctl.getState()
        var k = rng.intIn(0, 3)
        if k == 0 { return "w" }
        if (st == Id.halftime) {
            kickoffKo(r, &exp, &errs)
            return "kickoff"
        }
        if (st == Id.fullTime) {
            extraTime(r, &exp, &errs)
            return "et"
        }
        if (k == 1) {
            r.ctl.onButton()
            return ((st == Id.playing) ? "pause" : "resume")
        }
        if (k == 2) {
            r.ctl.onGoal(rng.bool())
            exp.add("setSessionFields")
            return "goal"
        }
        if (r.ctl.getPeriod() < r.ctl.numPeriods() + 2) {
            endHalfKo(r, &exp, &errs)
            return "endHalf"
        }
        return "w"
    }

    private func toFullTimeKo(_ rng: Prng, _ r: ElRig, _ exp: inout [String], _ errs: inout [String]) {
        var guard_ = 0
        while (guard_ < 20 && errs.isEmpty) {
            var st = r.ctl.getState()
            if (st == Id.fullTime) {
                if r.ctl.getPeriod() == r.ctl.numPeriods() && rng.bool() { extraTime(r, &exp, &errs) } else { return }
            } else if (st == Id.halftime) {
                kickoffKo(r, &exp, &errs)
            } else {
                if (st == Id.playing && rng.bool()) {
                    r.ctl.onButton()
                    r.pass(rng.intIn(0, 30000).toLong())
                }
                endHalfKo(r, &exp, &errs)
            }
            r.pass(rng.intIn(0, 90000).toLong())
            guard_ += 1
        }
        if errs.isEmpty && r.ctl.getState() != Id.fullTime { errs.add("did not reach FULL_TIME, state \(ks(r.ctl.getState()))") }
    }

    private func finishKo(_ rng: Prng, _ r: ElRig, _ exp: inout [String], _ want: Int, _ held: inout [Int64], _ errs: inout [String]) -> Int {
        var kind = want
        var st = r.ctl.getState()
        var n = r.ctl.numPeriods()
        if kind == K_ENDED_AT_HALFTIME && st != Id.halftime && st != Id.fullTime && r.ctl.getPeriod() == n + 2 { kind = K_FINISHED }
        if (kind == K_ENDED_AT_HALFTIME) {
            if st == Id.playing || st == Id.paused { endHalfKo(r, &exp, &errs) }
            if r.ctl.getState() == Id.fullTime { extraTime(r, &exp, &errs) }
            r.pass(rng.intIn(0, 300000).toLong())
            held[0] = r.ctl.halftimeMs()
            r.ctl.onEndMatchConfirmed()
            exp.add("stop")
        } else if (kind == K_STOPPED) {
            if (st == Id.fullTime) {
                extraTime(r, &exp, &errs)
                st = Id.halftime
            }
            if (st == Id.halftime) {
                kickoffKo(r, &exp, &errs)
                st = Id.playing
            }
            if st == Id.playing { r.ctl.onButton() }
            r.ctl.onStopTapped()
            exp.add("stop")
        } else {
            toFullTimeKo(rng, r, &exp, &errs)
            if (kind == K_FINISHED) {
                if rng.bool() { r.ctl.onEndMatchConfirmed() } else { r.ctl.onFullTimeEndMatch() }
                exp.add("stop")
            } else {
                r.ctl.onPenaltiesChosen()
                if r.ctl.getState() != Id.shootout { errs.add("Penalties gave state \(ks(r.ctl.getState())), expected SHOOTOUT") }
                var kicks = 0
                var steps = rng.intIn(0, 8)
                for i in 0..<steps {
                    if (kicks > 0 && rng.intIn(0, 3) == 0) {
                        if (r.ctl.onUndoKick()) {
                            exp.add("setKnockoutFields")
                            kicks -= 1
                        } else {
                            errs.add("Undo kick with \(ks(kicks)) Kicks returned false")
                        }
                    } else {
                        r.ctl.onKick(rng.bool(), rng.bool())
                        exp.add("setKnockoutFields")
                        kicks += 1
                    }
                    r.pass(rng.intIn(0, 30000).toLong())
                }
                var sh = r.ctl.shootout()
                if sh == nil || sh!.size() != kicks { errs.add("Shootout size \(ks(sh?.size() ?? -1)), expected \(ks(kicks))") }
                held[1] = kicks.toLong()
                r.ctl.onEndShootoutConfirmed()
                exp.addAll(["setKnockoutFields", "stop"])
            }
        }
        return kind
    }

    /** Reference log without the Garmin field calls (Kotlin logs lifecycle calls only). */
    private lazy var lifecycle = { [self] (exp: [String]) in exp.filterNot { $0.startsWith("set") } }

        func testElapsedPreservationProperty() {
        var kinds = Array(repeating: 0, count: 4)
        var expReason = [EndReason.finished, EndReason.endedAtHalftime, EndReason.stopped, EndReason.endedAtShootout]
        for itv in 0..<P7_ITERATIONS {
            var seed = P7_SEED + itv
            var rng = Prng(seed)
            var r = ElRig(rng.intIn(2, 4), rng.intIn(1, 5))
            var koRng = Prng(seed + KO_OFFSET)
            var ko = koRng.intIn(0, 2) == 0
            if ko { r.ctl.applyKnockout(true) }
            var errs = [String]()
            var exp = [String]()
            r.ctl.onButton()
            exp.addAll(((ko) ? ["create", "setSessionFields", "setKnockoutFields", "start"] : ["create", "setSessionFields", "start"]))
            var log = ((ko) ? "ko kickoff" : "kickoff")
            var want = ((ko) ? koRng.intIn(0, 3) : itv % 3)
            var maxPeriod = ((want == K_ENDED_AT_HALFTIME) ? r.ctl.numPeriods() - 1 : r.ctl.numPeriods())
            func bad(_ msg: String) -> Void { return fail("Property 7 failed: seed \(ks(seed)) [\(ks(log))]: \(ks(msg))") }
            for i in 0..<P7_PREFIX_STEPS {
                log += " " + (((ko) ? stepKo(rng, r, &exp, &errs) : step(rng, r, &exp, maxPeriod)))
                if errs.isNotEmpty() { bad(errs[0]) }
                var ms = rng.intIn(0, 120000)
                r.pass(ms.toLong())
                log += " w\(ks(ms))"
                if !live(r) { bad("state \(ks(r.ctl.getState())) summaryElapsedMs \(ks(r.ctl.summaryElapsedMs())) != snapshot \(ks(r.ctl.snapshot().elapsedTimeMs))") }
            }
            var held = Array(repeating: Int64(0), count: 2)
            var kind = ((ko) ? finishKo(rng, r, &exp, want, &held, &errs) : finish(rng, r, &exp, want, &held))
            if errs.isNotEmpty() { bad(errs[0]) }
            kinds[kind] += 1
            var atEnd = r.rec.elapsedMs()
            var clockAtEnd = r.ctl.clockMs()
            log += " end kind \(ks(kind)) @\(ks(atEnd))"
            if (r.ctl.getState() != Id.summary || r.ctl.endReason() != expReason[kind]) {
                bad("after end state \(ks(r.ctl.getState())) reason \(ks(r.ctl.endReason()))")
            }
            var after = Int64(0)
            var doneAt = rng.intIn(0, P7_AFTER_STEPS - 1)
            for s in 0..<P7_AFTER_STEPS {
                if (s == doneAt) {
                    r.ctl.onSummaryDone()
                    log += " done"
                }
                var ms = rng.intIn(1, 60000)
                r.pass(ms.toLong())
                after += ms
                log += " w\(ks(ms))"
                if (kind != K_STOPPED && r.ctl.summaryElapsedMs() != atEnd) {
                    bad("state \(ks(r.ctl.getState())) summaryElapsedMs \(ks(r.ctl.summaryElapsedMs())), expected frozen \(ks(atEnd))")
                }
                var expClock = ((kind == K_STOPPED) ? clockAtEnd + after : clockAtEnd)
                if r.ctl.clockMs() != expClock { bad("clock \(ks(r.ctl.clockMs())), expected \(ks(expClock))") }
            }
            r.ctl.onResumeChosen()
            exp.add("start")
            log += " resume"
            var clockNow = ((kind == K_STOPPED) ? clockAtEnd + after : clockAtEnd)
            switch kind {
                case K_ENDED_AT_HALFTIME:
                    if (r.ctl.getState() != Id.halftime || r.ctl.halftimeMs() != held[0]) {
                    bad("Resume gave state \(ks(r.ctl.getState())) halftime \(ks(r.ctl.halftimeMs())), expected HALFTIME \(ks(held[0]))")
                }
                case K_ENDED_AT_SHOOTOUT:
                    var sh = r.ctl.shootout()
                    if (r.ctl.getState() != Id.shootout || r.ctl.clockMs() != clockAtEnd || sh == nil || sh!.size().toLong() != held[1]) {
                        bad("Resume gave state \(ks(r.ctl.getState())) clock \(ks(r.ctl.clockMs())) kicks \(ks(sh?.size()))")
                    }
                default:
                    if (r.ctl.getState() != Id.playing || r.ctl.clockMs() != clockNow) {
                    bad("Resume gave state \(ks(r.ctl.getState())) clock \(ks(r.ctl.clockMs())), expected PLAYING \(ks(clockNow))")
                }
            }
            var d = rng.intIn(1, 30000).toLong()
            r.pass(d)
            log += " w\(ks(d))"
            switch kind {
                case K_ENDED_AT_HALFTIME:
                    if (r.ctl.halftimeMs() != held[0] + d || r.ctl.clockMs() != clockAtEnd) {
                    bad("halftime \(ks(r.ctl.halftimeMs())) clock \(ks(r.ctl.clockMs())), expected \(ks(held[0] + d)) / \(ks(clockAtEnd))")
                }
                case K_ENDED_AT_SHOOTOUT:
                    if r.ctl.clockMs() != clockAtEnd { bad("Shootout clock \(ks(r.ctl.clockMs())), expected \(ks(clockAtEnd))") }
                default:
                    if r.ctl.clockMs() != clockNow + d { bad("clock \(ks(r.ctl.clockMs())), expected \(ks(clockNow + d))") }
            }
            if !live(r) { bad("after Resume summaryElapsedMs \(ks(r.ctl.summaryElapsedMs())) != snapshot \(ks(r.ctl.snapshot().elapsedTimeMs))") }
            if r.rec.calls != lifecycle(exp) { bad("recorder log \(ks(r.rec.calls)) != reference \(ks(lifecycle(exp)))") }
        }
        assertTrue(kinds[K_FINISHED] > 0 && kinds[K_ENDED_AT_HALFTIME] > 0 && kinds[K_STOPPED] > 0, "Property 7: vacuous run \(ks(kinds.toList()))")
    }
}

// Hoisted from the Kotlin companion object.

private let P6_ITERATIONS = 100
private let P6_PREFIX_STEPS = 12
private let P6_AFTER_STEPS = 10
private let P6_SEED = 24000
private let KO_OFFSET = 500000

private let P7_ITERATIONS = 100
private let P7_PREFIX_STEPS = 10
private let P7_AFTER_STEPS = 8
private let P7_SEED = 34000
private let K_FINISHED = 0
private let K_ENDED_AT_HALFTIME = 1
private let K_STOPPED = 2
private let K_ENDED_AT_SHOOTOUT = 3

