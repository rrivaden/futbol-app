// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerKnockoutOffPreservationTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerKnockoutOffPreservationTest.mc.
// Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
//
// For any regulation-only intent sequence with Knockout off from kickoff to Save, Discard or
// exit, the controller matches a reference model of the pre-extra-time controller after every
// step: state, Period, end reason, lock, clock, stoppage, halftime timer, settings, score,
// alerts, GPS calls, the recorder log, the session facts and the closed laps; the FieldSpec has
// knockoutFields false and the knockout facts stay nil.
// **Validates: Requirements 1.10, 11.1, 11.3, 11.4, 11.5, 11.9 (extra-time-and-penalties)**
//
// Re-expressed (plan: "lifecycle log identical and knockout facts nil"): the model log keeps
// the Garmin names and the field calls are filtered out before comparing with the Kotlin
// lifecycle log; the session field arguments are compared with the session facts
// (halfLen, numPeriods, position, home, away), which only the session push writes; the last
// lap field arguments are not compared at every step, because the Kotlin period/stoppage facts
// are shared with the live values; they are compared at every lap close (factsAtLapClose
// against the model's closed laps). The six Garmin watchdog splits (6 x 20 seeds) are one test.
final class MatchControllerKnockoutOffPreservationTests: XCTestCase {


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
        lazy var lapIdx = 0
        lazy var op = -1
        lazy var arg: Any? = nil
    }

    /** Reference model of the pre-extra-time controller and its port calls. */
    private final class Model {
        var time: FakeTime!
        init(_ time: FakeTime) {
            self.time = time
        }
        convenience init(time: FakeTime) {
            self.init(time)
        }
        lazy var state = Id.preMatch
        lazy var period = 0
        lazy var endReason: EndReason? = nil
        lazy var lockedOn = false
        lazy var startFailed = false
        lazy var clkAcc = Int64(0)
        lazy var clkStartMs = Int64(0)
        lazy var clkRun = false
        lazy var alertFired = false
        lazy var alerts = 0
        lazy var goalTicks = 0
        lazy var htStart: Int64? = nil
        lazy var htHeld = Int64(0)
        lazy var hasScore = false
        lazy var home = 0
        lazy var away = 0
        lazy var goals = [Bool]()
        lazy var halfLen = 45
        lazy var numPeriods = 2
        lazy var position = 0
        lazy var scoreSetting = true
        lazy var clockDown = true
        lazy var etLen = 15
        lazy var calls = [String]()
        lazy var closedLaps = [(Int?, Int?)]()
        lazy var lapPeriod: Int? = nil
        lazy var lapStop: Int? = nil
        lazy var sHalf: Int? = nil
        lazy var sNum: Int? = nil
        lazy var sPos: Int? = nil
        lazy var sHome: Int? = nil
        lazy var sAway: Int? = nil
        lazy var gpsOn = false
        lazy var gpsEn = 0
        lazy var gpsDis = 0
        lazy var kickoffs = 0
        lazy var halftimes = 0
        lazy var finishes = 0
        lazy var sessionsEnded = 0

        func clock() -> Int64 { return ((clkRun) ? clkAcc + (time.nowMs() - clkStartMs) : clkAcc) }
        private func clkStart() {
            if (!clkRun) {
                clkStartMs = time.nowMs()
                clkRun = true
            }
        }
        private func clkStop() {
            if (clkRun) {
                clkAcc += time.nowMs() - clkStartMs
                clkRun = false
            }
        }
        private func clkReset() {
            clkAcc = 0
            clkStartMs = 0
            clkRun = false
        }

        func stoppageMs() -> Int64 {
            var s = clock() - halfLen * Int64(60000)
            return ((s > 0) ? s : 0)
        }
        func halftimeMs() -> Int64 {
            var t = htStart
            return ((state == Id.halftime && t != nil) ? time.nowMs() - t! : 0)
        }
        lazy var inSession = { [self] () in state != Id.preMatch }
        lazy var inPeriod = { [self] () in state == Id.playing || state == Id.paused }
        func minNumPeriods() -> Int { return { () in if (inPeriod() || state == Id.summary || state == Id.saveMenu) {
            return period
        } else if (state == Id.halftime) {
            return period + 1
        } else {
            return 1
        } }() }

        private func setLapFields() {
            calls.add("setLapFields")
            lapPeriod = period
            var ms = stoppageMs()
            var s = ((ms <= 0) ? 0 : ms / 1000)
            lapStop = (((s > 65535) ? 65535 : s)).toInt()
        }
        private func pushSession() {
            calls.add("setSessionFields")
            sHalf = halfLen
            sNum = numPeriods
            sPos = position
            sHome = ((hasScore) ? home : nil)
            sAway = ((hasScore) ? away : nil)
        }
        private func closeLap() {
            closedLaps.add((lapPeriod, lapStop))
        }
        private func gpsEnable() {
            gpsEn += 1
            gpsOn = true
        }
        private func gpsDisable() {
            gpsDis += 1
            gpsOn = false
        }
        private func reset() {
            state = Id.preMatch
            period = 0
            endReason = nil
            lockedOn = false
            htStart = nil
            htHeld = 0
            alertFired = false
            clkReset()
            hasScore = false
            home = 0
            away = 0
            goals.clear()
            sessionsEnded += 1
        }

        func button(_ createFails: Bool) {
            switch state {
                case Id.preMatch:
                    calls.add("create")
                    if (createFails) {
                        startFailed = true
                        return
                    }
                    startFailed = false
                    hasScore = scoreSetting
                    home = 0
                    away = 0
                    goals.clear()
                    endReason = nil
                    lockedOn = false
                    htStart = nil
                    htHeld = 0
                    pushSession()
                    calls.add("start")
                    period = 1
                    clkReset()
                    clkStart()
                    alertFired = false
                    gpsEnable()
                    state = Id.playing
                    kickoffs += 1
                case Id.playing:
                    state = Id.paused
                case Id.paused:
                    state = Id.playing
                case Id.halftime:
                    setLapFields()
                    calls.add("addLap")
                    closeLap()
                    period += 1
                    clkReset()
                    clkStart()
                    alertFired = false
                    htStart = nil
                    gpsEnable()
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
                endReason = EndReason.stopped
                lockedOn = false
                calls.add("stop")
                state = Id.summary
            }
        }

        func summaryDone() {
            if state == Id.summary { state = Id.saveMenu }
        }

        func endHalf() {
            if !inPeriod() { return }
            if (period < numPeriods) {
                setLapFields()
                clkStop()
                gpsDisable()
                htStart = time.nowMs()
                state = Id.halftime
                halftimes += 1
            } else {
                clkStop()
                setLapFields()
                endReason = EndReason.finished
                lockedOn = false
                calls.add("stop")
                state = Id.summary
                finishes += 1
            }
        }

        func endMatch() {
            if (state == Id.halftime) {
                htHeld = halftimeMs()
                htStart = nil
                endReason = EndReason.endedAtHalftime
                lockedOn = false
                calls.add("stop")
                state = Id.summary
            }
        }

        func resumeChosen() {
            if state != Id.saveMenu { return }
            if (endReason == EndReason.endedAtHalftime) {
                htStart = time.nowMs() - htHeld
                htHeld = 0
                endReason = nil
                if (numPeriods <= period) {
                    numPeriods = period + 1
                    pushSession()
                }
                calls.add("start")
                state = Id.halftime
                return
            }
            if endReason == EndReason.finished { clkStart() }
            calls.add("start")
            endReason = nil
            state = Id.playing
        }

        func save(_ fails: Bool) -> Bool {
            if state != Id.saveMenu { return false }
            setLapFields()
            pushSession()
            calls.add("save")
            if fails { return false }
            closeLap()
            gpsDisable()
            reset()
            return true
        }

        func discard(_ fails: Bool) -> Bool {
            if state != Id.saveMenu { return false }
            calls.add("discard")
            if fails { return false }
            gpsDisable()
            reset()
            return true
        }

        func tick() {
            if (clkRun && !alertFired && clock() >= halfLen * Int64(60000)) {
                alertFired = true
                alerts += 1
            }
        }

        func setLocked(_ on: Bool) {
            if (!on) {
                lockedOn = false
            } else if (inPeriod() || state == Id.halftime) {
                lockedOn = true
            }
        }

        func goal(_ h: Bool) {
            if !hasScore || lockedOn || !inPeriod() { return }
            if h { home += 1 } else { away += 1
            goals.add(h) }
            goalTicks += 1
            pushSession()
        }

        func undoGoal() -> Bool {
            var n = goals.count
            if !hasScore || !inPeriod() || n == 0 { return false }
            if goals[n - 1] { home -= 1 } else { away -= 1
            goals.removeAt(n - 1) }
            pushSession()
            return true
        }

        func applyHalfLength(_ v: Int) -> Bool {
            if v < 1 || v > 60 { return false }
            halfLen = v
            if halfLen * Int64(60000) > clock() { alertFired = false }
            if etLen > halfLen { etLen = halfLen }
            if inSession() { pushSession() }
            return true
        }

        func applyEtLength(_ v: Int) -> Bool {
            if v < 1 || v > halfLen { return false }
            etLen = v
            return true
        }

        func applyNumPeriods(_ v: Int) -> Bool {
            var lo = minNumPeriods()
            if lo < 1 { lo = 1 }
            if v < lo || v > 4 { return false }
            numPeriods = v
            if inSession() { pushSession() }
            return true
        }

        func applyPosition(_ v: Int) -> Bool {
            if v < 0 || v > 4 { return false }
            position = v
            if inSession() { pushSession() }
            return true
        }

        func appExit() {
            if (inSession()) {
                setLapFields()
                pushSession()
                calls.add("stop")
                calls.add("save")
                closeLap()
                reset()
            }
            gpsDisable()
        }
    }

    private func check(_ r: Rig, _ m: Model) -> String? {
        var c = r.ctl
        if (c.getState() != m.state || c.getPeriod() != m.period || c.endReason() != m.endReason) {
            return "state/period/endReason \(ks(c.getState()))/\(ks(c.getPeriod()))/\(ks(c.endReason())) != model \(ks(m.state))/\(ks(m.period))/\(ks(m.endReason))"
        }
        if c.isLocked() != m.lockedOn || c.startFailed() != m.startFailed { return "lock/startFailed" }
        if (c.clockMs() != m.clock() || c.stoppageMs() != m.stoppageMs()) {
            return "clock/stoppage \(ks(c.clockMs()))/\(ks(c.stoppageMs())) != model \(ks(m.clock()))/\(ks(m.stoppageMs()))"
        }
        if c.halftimeMs() != m.halftimeMs() { return "halftimeMs \(ks(c.halftimeMs())) != model \(ks(m.halftimeMs()))" }
        if (c.periodLengthMin() != m.halfLen || c.numPeriods() != m.numPeriods || c.minNumPeriods() != m.minNumPeriods()) {
            return "periodLength/numPeriods/min \(ks(c.periodLengthMin()))/\(ks(c.numPeriods()))/\(ks(c.minNumPeriods())) != model \(ks(m.halfLen))/\(ks(m.numPeriods))/\(ks(m.minNumPeriods()))"
        }
        if c.isLastPeriod() != (m.inSession() && m.period >= m.numPeriods) ||
            c.endHalfDue() != (m.state == Id.playing && m.clock() >= m.halfLen * Int64(60000))
         { return "isLastPeriod/endHalfDue \(ks(c.isLastPeriod()))/\(ks(c.endHalfDue()))" }
        if c.scoreEnabled() != m.hasScore || c.homeScore() != (((m.hasScore) ? m.home : nil)) ||
            c.awayScore() != (((m.hasScore) ? m.away : nil))
         { return "score \(ks(c.scoreEnabled())) \(ks(c.homeScore()))-\(ks(c.awayScore())) != model \(ks(m.hasScore)) \(ks(m.home))-\(ks(m.away))" }
        var alr = r.r.alr
        if (alr.endOfHalfCount != m.alerts || c.alertCount() != m.alerts || alr.goalTickCount != m.goalTicks) {
            return "alerts/goalTicks \(ks(alr.endOfHalfCount))/\(ks(alr.goalTickCount)) != model \(ks(m.alerts))/\(ks(m.goalTicks))"
        }
        if (alr.shootoutDecidedCount != 0 || c.decidedCount() != 0 || c.etPlayed() || c.shootout() != nil || c.offersExtraTime()) {
            return "knockout read model not idle"
        }
        var s = r.r.settings
        if s.knockout() || s.halfLength() != m.halfLen || s.etLength() != m.etLen || s.position() != m.position ||
            s.scoreEnabled() != m.scoreSetting || s.clockDown() != m.clockDown
         { return "settings differ (knockout \(ks(s.knockout())), et \(ks(s.etLength())) vs \(ks(m.etLen)))" }
        var g = r.r.gps
        if (g.enabled != m.gpsOn || g.enableCalls != m.gpsEn || g.disableCalls != m.gpsDis) {
            return "GPS \(ks(g.enabled)) \(ks(g.enableCalls))/\(ks(g.disableCalls)) != model \(ks(m.gpsOn)) \(ks(m.gpsEn))/\(ks(m.gpsDis))"
        }
        var lifecycle = m.calls.filterNot { $0.startsWith("set") }
        if r.r.rec.calls != lifecycle { return "recorder log \(ks(r.r.rec.calls)) != model \(ks(lifecycle))" }
        var f = r.r.rec.facts
        var session = [f?.halfLen, f?.numPeriods, f?.position, f?.home, f?.away]
        var mSession = [m.sHalf, m.sNum, m.sPos, m.sHome, m.sAway]
        if session != mSession { return "session facts \(ks(session)) != model \(ks(mSession))" }
        if f?.etLen != nil || f?.penHome != nil || f?.penAway != nil { return "knockout facts written: \(ks(f))" }
        var rl = r.r.rec.factsAtLapClose
        if rl.count != m.closedLaps.count { return "closed laps \(ks(rl.count)) != model \(ks(m.closedLaps.count))" }
        for j in r.lapIdx..<rl.count {
            var got = (rl[j]?.period, rl[j]?.stoppageSec)
            if got != m.closedLaps[j] { return "closed lap \(ks(j)): \(ks(got)) != model \(ks(m.closedLaps[j]))" }
        }
        r.lapIdx = rl.count
        return nil
    }

    private func doOp(_ op: Int, _ rng: Prng, _ r: Rig, _ m: Model, _ allowFail: Bool) -> String? {
        var c = r.ctl
        var rec = r.r.rec
        r.op = op
        r.arg = nil
        switch op {
            case OP_BUTTON:
                var kickoff = m.state == Id.preMatch
                var cf = allowFail && kickoff && rng.intIn(0, 5) == 0
                r.arg = cf
                rec.failCreate = cf
                c.onButton()
                rec.failCreate = false
                m.button(cf)
                if (kickoff && !cf) {
                    var spec = rec.createdFields
                    if (spec == nil || spec!.knockoutFields || spec!.scoreFields != m.hasScore) {
                        return "kickoff FieldSpec wrong (knockoutFields must be false)"
                    }
                }
            case OP_RESUME_TAP:
                c.onResumeTapped(); m.resumeTap()
            case OP_STOP_TAP:
                c.onStopTapped(); m.stopTap()
            case OP_END_HALF:
                c.onEndHalfConfirmed(); m.endHalf()
            case OP_END_MATCH:
                c.onEndMatchConfirmed(); m.endMatch()
            case OP_SUMMARY_DONE:
                c.onSummaryDone(); m.summaryDone()
            case OP_RESUME:
                c.onResumeChosen(); m.resumeChosen()
            case OP_SAVE:
                var sf = allowFail && rng.intIn(0, 3) == 0
                r.arg = sf
                rec.failSave = sf
                var got = c.onSaveChosen()
                rec.failSave = false
                if got != m.save(sf) { return "onSaveChosen returned \(ks(got))" }
            case OP_DISCARD:
                var df = allowFail && rng.intIn(0, 3) == 0
                r.arg = df
                rec.failDiscard = df
                var got = c.onDiscardConfirmed()
                rec.failDiscard = false
                if got != m.discard(df) { return "onDiscardConfirmed returned \(ks(got))" }
            case OP_GOAL:
                var h = rng.bool()
                r.arg = h
                c.onGoal(h)
                m.goal(h)
            case OP_UNDO:
                var got = c.onUndoGoal()
                if got != m.undoGoal() { return "onUndoGoal returned \(ks(got))" }
            case OP_LOCK:
                var on = rng.intIn(0, 2) != 0
                r.arg = on
                c.setLocked(on)
                m.setLocked(on)
            case OP_HALF_LEN:
                var hl = rng.intIn(0, 61)
                r.arg = hl
                if c.applyHalfLength(hl) != m.applyHalfLength(hl) { return "applyHalfLength result differs" }
            case OP_ET_LEN:
                var el = rng.intIn(-1, m.halfLen + 2)
                r.arg = el
                if c.applyEtLength(el) != m.applyEtLength(el) { return "applyEtLength result differs" }
            case OP_NUM_PERIODS:
                var np = rng.intIn(0, 5)
                r.arg = np
                if c.applyNumPeriods(np) != m.applyNumPeriods(np) { return "applyNumPeriods result differs" }
            case OP_POSITION:
                var pos = rng.intIn(-1, 5)
                r.arg = pos
                if c.applyPosition(pos) != m.applyPosition(pos) { return "applyPosition result differs" }
            case OP_SCORE_ON:
                var so = rng.bool()
                r.arg = so
                if !c.applyScoreEnabled(so) { return "applyScoreEnabled rejected" }
                m.scoreSetting = so
            case OP_CLOCK_DOWN:
                var cd = rng.bool()
                r.arg = cd
                if !c.applyClockDown(cd) { return "applyClockDown rejected" }
                m.clockDown = cd
            case OP_TICK:
                c.tick(); m.tick()
            case OP_OVERRUN:
                var over = m.halfLen * Int64(60000) - m.clock() + rng.intIn(0, 5 * 60000)
                if over < 0 { over = rng.intIn(0, 60000).toLong() }
                r.arg = over
                r.r.time.advance(over)
                c.tick()
                m.tick()
            case OP_EXIT:
                c.onAppExit(); m.appExit()
            case OP_EXTRA_TIME:
                c.onExtraTimeChosen()
            case OP_PENALTIES:
                c.onPenaltiesChosen()
            case OP_KICK:
                c.onKick(rng.bool(), rng.bool())
            case OP_UNDO_KICK:
                if c.onUndoKick() { return "onUndoKick returned true" }
            case OP_END_SHOOTOUT:
                c.onEndShootoutConfirmed()
            case OP_FT_END_MATCH:
                c.onFullTimeEndMatch()
            default:
                var ms = (((rng.intIn(0, 3) == 0) ? rng.intIn(0, 1000) : rng.intIn(0, 8 * 60000))).toLong()
                r.arg = ms
                r.r.time.advance(ms)
                if (rng.bool()) {
                    c.tick()
                    m.tick()
                }
        }
        return nil
    }

    private func randomOp(_ rng: Prng) -> Int {
        var k = rng.intIn(0, 63)
        return { () in if (k < 7) {
            return OP_BUTTON
        } else if (k < 9) {
            return OP_RESUME_TAP
        } else if (k < 10) {
            return OP_STOP_TAP
        } else if (k < 15) {
            return OP_END_HALF
        } else if (k < 17) {
            return OP_END_MATCH
        } else if (k < 18) {
            return OP_SUMMARY_DONE
        } else if (k < 20) {
            return OP_RESUME
        } else if (k < 22) {
            return OP_SAVE
        } else if (k < 23) {
            return OP_DISCARD
        } else if (k < 26) {
            return OP_GOAL
        } else if (k < 27) {
            return OP_UNDO
        } else if (k < 29) {
            return OP_LOCK
        } else if (k < 30) {
            return OP_HALF_LEN
        } else if (k < 32) {
            return OP_ET_LEN
        } else if (k < 33) {
            return OP_NUM_PERIODS
        } else if (k < 34) {
            return OP_POSITION
        } else if (k < 35) {
            return OP_SCORE_ON
        } else if (k < 36) {
            return OP_CLOCK_DOWN
        } else if (k < 38) {
            return OP_TICK
        } else if (k < 43) {
            return OP_OVERRUN
        } else if (k < 44) {
            return ((rng.intIn(0, 2) == 0) ? OP_EXIT : OP_TICK)
        } else if (k < 50) {
            return OP_EXTRA_TIME + (k - 44)
        } else {
            return OP_ADVANCE
        } }()
    }

    private func finalOp(_ m: Model, _ mode: Int) -> Int {
        if mode == 0 { return OP_EXIT }
        return { () in switch m.state {
            case Id.playing, Id.paused:
                return OP_END_HALF
            case Id.halftime:
                return OP_END_MATCH
            case Id.summary:
                return OP_SUMMARY_DONE
            default:
                return ((mode == 1) ? OP_SAVE : OP_DISCARD)
        } }()
    }

        func testKnockoutOffPreservation() {
        var kickoffs = 0
        var halftimes = 0
        var finishes = 0
        var ended = 0
        var alerts = 0
        for itv in 0..<ITERATIONS {
            var seed = SEED + itv
            var rng = Prng(seed)
            var r = Rig(rng.intIn(0, 1000000).toLong())
            var m = Model(r.r.time)
            func bad(_ step: Int, _ msg: String) -> Void { let opName = r.op < NAMES.count ? NAMES[r.op] : "op\(ks(r.op))"; let argText = r.arg.map { " \(ks($0))" } ?? ""; return xfail("Property 9 failed: seed \(ks(seed)), step \(ks(step)) (\(ks(opName))\(ks(argText))): \(ks(msg))") }
            if r.r.settings.knockout() { bad(0, "Knockout is on at start") }
            (doOp(OP_BUTTON, rng, r, m, false) ?? check(r, m)).let_ { bad(0, $0) }
            var step = 1
            while (step <= RANDOM_STEPS) {
                (doOp(randomOp(rng), rng, r, m, true) ?? check(r, m)).let_ { e in bad(step, e) }
                step += 1
            }
            var mode = rng.intIn(0, 2)
            var f = 0
            while (f < FINAL_STEPS && m.state != Id.preMatch) {
                (doOp(finalOp(m, mode), rng, r, m, false) ?? check(r, m)).let_ { e in bad(step + f, e) }
                f += 1
            }
            if m.state != Id.preMatch { bad(step + FINAL_STEPS, "Match did not end (state \(ks(m.state)))") }
            if r.r.rec.facts?.etLen != nil { bad(step + FINAL_STEPS, "knockout facts written") }
            kickoffs += m.kickoffs
            halftimes += m.halftimes
            finishes += m.finishes
            ended += m.sessionsEnded
            alerts += m.alerts
        }
        assertTrue(
            kickoffs > 0 && halftimes > 0 && finishes > 0 && alerts > 0 && ended >= ITERATIONS,
            "Property 9: vacuous run (kickoffs \(ks(kickoffs)), halftimes \(ks(halftimes)), finishes \(ks(finishes)), alerts \(ks(alerts)), ended \(ks(ended)))",
        )
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 120
private let RANDOM_STEPS = 32
private let FINAL_STEPS = 8
private let SEED = 90900
private let OP_BUTTON = 0
private let OP_RESUME_TAP = 1
private let OP_STOP_TAP = 2
private let OP_END_HALF = 3
private let OP_END_MATCH = 4
private let OP_SUMMARY_DONE = 5
private let OP_RESUME = 6
private let OP_SAVE = 7
private let OP_DISCARD = 8
private let OP_GOAL = 9
private let OP_UNDO = 10
private let OP_LOCK = 11
private let OP_HALF_LEN = 12
private let OP_ET_LEN = 13
private let OP_NUM_PERIODS = 14
private let OP_POSITION = 15
private let OP_SCORE_ON = 16
private let OP_CLOCK_DOWN = 17
private let OP_TICK = 18
private let OP_OVERRUN = 19
private let OP_EXIT = 20
private let OP_EXTRA_TIME = 21
private let OP_PENALTIES = 22
private let OP_KICK = 23
private let OP_UNDO_KICK = 24
private let OP_END_SHOOTOUT = 25
private let OP_FT_END_MATCH = 26
private let OP_ADVANCE = 27
private let NAMES = [
    "button", "resumeTap", "stopTap", "endHalf", "endMatch", "summaryDone", "resumeChosen", "save", "discard",
    "goal", "undoGoal", "setLocked", "halfLength", "etLength", "numPeriods", "position", "scoreEnabled",
    "clockDown", "tick", "overrun", "appExit", "extraTime", "penalties", "kick", "undoKick", "endShootout",
    "fullTimeEndMatch", "advance",
]

