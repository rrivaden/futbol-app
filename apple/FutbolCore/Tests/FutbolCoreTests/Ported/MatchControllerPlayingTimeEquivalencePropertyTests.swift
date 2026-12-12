// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerPlayingTimeEquivalencePropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id
private typealias EndReason = MatchState.EndReason

// Port of garmin/test/MatchControllerPlayingTimeEquivalencePropertyTest.mc.
// in-match-focus-loss-hardening task 2, Properties 9 and 10 (Preservation: Playing Time equal
// to today's; existing match behaviour). The expected Playing Time comes from a test-only
// LegacyTimer stopwatch on the shared FakeTime, started and stopped by the test at the legacy
// Session timer's start() / stop() points (chosen by the intent and the model state, never by
// reading rec.calls), with per-Period baselines:
//   Playing Time = min(clock, timer(now) - timer(beginPeriod)).
// Each trace drives a MatchController through random intents and after every step checks the
// state, Period, Match Clock, lock, periodPlayingMs(), totalPlayingMs(), every periodStats()
// entry (Playing Time, HR, speed and, in the distance variant, d(end) - d(begin)), the closed
// laps and the alert counts against an independent reference model.
// Same seeds (63000 + 0...199), draw order, 50 steps per trace and 20 traces per test as the
// Garmin test; a failure message names seed and step.
// Re-expressed: `rec.closedLaps` [period, stoppageSec] is `factsAtLapClose` (period,
// stoppageSec); `FitSchema.stoppageSec` is `MatchFacts.secU16`.
final class MatchControllerPlayingTimeEquivalencePropertyTests: XCTestCase {
    private static let seedBase = 63000
    private static let traceSteps = 50
    private static let tracesPerTest = 20
    private static let maxKicks = 30

    /// Stopwatch on the shared FakeTime; start() and stop() are idempotent (as MatchClock).
    private final class LegacyTimer {
        private let time: FakeTime
        private(set) var running = false
        private var accMs: Int64 = 0
        private var fromMs: Int64 = 0

        init(_ time: FakeTime) { self.time = time }

        func start() {
            if !running {
                fromMs = time.nowMs()
                running = true
            }
        }

        func stop() {
            if running {
                accMs += time.nowMs() - fromMs
                running = false
            }
        }

        func reset() {
            accMs = 0
            running = false
        }

        func valueMs() -> Int64 { running ? accMs + (time.nowMs() - fromMs) : accMs }
    }

    /// One Period of the reference model.
    private final class LegacyPeriod {
        let period: Int
        let baseTimerMs: Int64
        let beginDist: Double?
        var open = true
        var endTimerMs: Int64 = 0
        var endClockMs: Int64 = 0
        var endDist: Double?
        var hrSum = 0
        var hrCount = 0
        var maxHr: Int?
        var maxSpeed: Double?

        init(_ period: Int, _ baseTimerMs: Int64, _ beginDist: Double?) {
            self.period = period
            self.baseTimerMs = baseTimerMs
            self.beginDist = beginDist
        }
    }

    private struct Lap: Equatable, CustomStringConvertible {
        let period: Int?
        let stoppageSec: Int?
        var description: String { "(\(ks(period)), \(ks(stoppageSec)))" }
    }

    private final class EqTrace {
        let seed: Int
        let distVariant: Bool
        let r = ControllerRig()
        var time: FakeTime { r.time }
        var rec: FakeRecorder { r.rec }
        var met: FakeMetrics { r.met }
        var alr: FakeAlerts { r.alr }
        var ctl: MatchController { r.ctl }
        let rng: Prng
        var step = 0

        // Reference model.
        var state = Id.preMatch
        var period = 0
        let numPeriods: Int
        var halfLen: Int
        var etLen: Int
        var ko: Bool
        var scoreSetting: Bool
        var scoreOn = false
        var locked = false
        var endReason: EndReason?
        var alertFired = false
        let timer: LegacyTimer // today's Session timer
        let clock: LegacyTimer // Match Clock
        var recs: [LegacyPeriod] = []
        var kicks: [Bool] = [] // home flag per Kick
        var expLaps: [Lap] = []
        var expEndOfHalf = 0
        var expGoalTick = 0
        var expDecided = 0

        init(_ seed: Int, _ distVariant: Bool) {
            self.seed = seed
            self.distVariant = distVariant
            rng = Prng(seed)
            timer = LegacyTimer(r.time)
            clock = LegacyTimer(r.time)
            numPeriods = rng.intIn(1, 2)
            r.ctl.applyNumPeriods(sInt(numPeriods))
            halfLen = rng.intIn(1, 10)
            r.ctl.applyHalfLength(sInt(halfLen))
            etLen = rng.intIn(1, halfLen < 8 ? halfLen : 8) // ET Length is 1...Half Length
            r.ctl.applyEtLength(sInt(etLen))
            ko = rng.bool()
            r.ctl.applyKnockout(.bool(ko))
            scoreSetting = rng.bool()
            r.ctl.applyScoreEnabled(.bool(scoreSetting))
            // Distance variant: always a distance; otherwise sometimes none.
            r.met.distanceM = (!distVariant && rng.intIn(0, 3) == 0) ? nil : 0.0
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure(
                "seed \(seed) step \(step) dist \(distVariant) ko \(ko) n \(numPeriods) state \(ctl.getState()) " +
                    "model \(state) period \(ctl.getPeriod()): \(msg)"
            )
        }

        // MARK: Reference values

        func legacyPlaying(_ p: LegacyPeriod) -> Int64 {
            let t = p.open ? timer.valueMs() : p.endTimerMs
            var c = p.open ? clock.valueMs() : p.endClockMs
            if c < 0 { c = 0 }
            var pl = t - p.baseTimerMs
            if pl < 0 { pl = 0 }
            return pl > c ? c : pl
        }

        func lenMs() -> Int64 { Int64(period > numPeriods ? etLen : halfLen) * 60000 }

        func homeKicks(_ home: Bool) -> Int { kicks.filter { $0 == home }.count }

        // MARK: Model transitions (today's start() / stop() points)

        func beginPeriod() {
            recs.append(LegacyPeriod(period, timer.valueMs(), met.distanceM))
        }

        func closePeriod() {
            guard let p = recs.last else { return }
            p.open = false
            p.endTimerMs = timer.valueMs()
            p.endClockMs = clock.valueMs()
            p.endDist = met.distanceM
        }

        func endMatch() {
            timer.stop() // save(), discard() and exit stop the timer
            state = .preMatch
            period = 0
            clock.reset()
            recs = []
            kicks = []
            locked = false
            endReason = nil
        }

        func recordLapBoundary() {
            expLaps.append(Lap(period: ctl.getPeriod(), stoppageSec: MatchFacts.secU16(ctl.stoppageMs())))
        }

        // MARK: Intents

        func advance() {
            let ms = Int64(1000 * rng.intIn(1, 180))
            if !distVariant || timer.running, let d = met.distanceM {
                met.distanceM = d + Double(rng.intIn(0, 400))
            }
            time.advance(ms)
            met.hr = rng.intIn(0, 9) == 0 ? nil : rng.intIn(80, 190)
            met.speedMps = rng.intIn(0, 9) == 0 ? nil : Double(rng.intIn(0, 90)) / 10.0
            // Model tick: end-of-half alert, then PLAYING samples.
            if clock.running && !alertFired && clock.valueMs() >= lenMs() {
                alertFired = true
                expEndOfHalf += 1
            }
            if state == .playing, let p = recs.last {
                if let hr = met.hr {
                    p.hrSum += hr
                    p.hrCount += 1
                    if p.maxHr == nil || hr > p.maxHr! { p.maxHr = hr }
                }
                if let sp = met.speedMps {
                    if p.maxSpeed == nil || sp > p.maxSpeed! { p.maxSpeed = sp }
                }
            }
            ctl.tick()
        }

        func kickoff() {
            ctl.onButton()
            timer.start()
            scoreOn = scoreSetting
            period = 1
            clock.reset()
            clock.start()
            alertFired = false
            locked = false
            endReason = nil
            kicks = []
            beginPeriod()
            state = .playing
        }

        func sideline() {
            ctl.onButton()
            timer.stop()
            state = .paused
        }

        func onPitch(_ byTap: Bool) {
            if byTap {
                ctl.onResumeTapped()
                if locked { return }
            } else {
                ctl.onButton()
            }
            timer.start()
            state = .playing
        }

        func stopTap() {
            ctl.onStopTapped()
            if !locked {
                endReason = .stopped
                state = .summary
            }
        }

        func endHalf() {
            ctl.onEndHalfConfirmed()
            clock.stop()
            timer.stop()
            closePeriod()
            if period == numPeriods + 2 || (period == numPeriods && ko) {
                state = .fullTime
            } else if period == numPeriods {
                endReason = .finished
                locked = false
                state = .summary
            } else {
                state = .halftime
            }
        }

        func goal() {
            ctl.onGoal(rng.bool())
            if scoreOn && !locked { expGoalTick += 1 }
        }

        func toggleLock() {
            let on = !locked
            ctl.setLocked(on)
            if !on || state == .playing || state == .paused || state == .halftime || state == .shootout {
                locked = on
            }
        }

        func toggleKnockout() {
            ko = !ko
            ctl.applyKnockout(.bool(ko))
        }

        func nextKickoff() {
            recordLapBoundary()
            ctl.onButton()
            period += 1
            clock.reset()
            clock.start()
            alertFired = false
            timer.start()
            beginPeriod()
            state = .playing
        }

        func endMatchInBreak() {
            ctl.onEndMatchConfirmed()
            endReason = state == .fullTime ? .finished : .endedAtHalftime
            locked = false
            state = .summary
        }

        func extraTime() {
            ctl.onExtraTimeChosen()
            if period == numPeriods { state = .halftime }
        }

        func penalties() {
            ctl.onPenaltiesChosen()
            kicks = []
            state = .shootout
        }

        func decided() -> Bool { ctl.shootout()?.isDecided() == true }

        func kick() {
            let home = rng.bool()
            let was = decided()
            ctl.onKick(home, rng.bool())
            if !locked && homeKicks(home) < MatchControllerPlayingTimeEquivalencePropertyTests.maxKicks {
                kicks.append(home)
                expGoalTick += 1
            }
            if !was && decided() { expDecided += 1 }
        }

        func undoKick() {
            let was = decided()
            ctl.onUndoKick()
            if !kicks.isEmpty { kicks.removeLast() }
            if !was && decided() { expDecided += 1 }
        }

        func endShootout() {
            ctl.onEndShootoutConfirmed()
            endReason = .endedAtShootout
            locked = false
            state = .summary
        }

        func leaveSummary(_ byButton: Bool) {
            if byButton { ctl.onButton() } else { ctl.onSummaryDone() }
            state = .saveMenu
        }

        func resume() {
            ctl.onResumeChosen()
            let why = endReason
            endReason = nil
            switch why {
            case .endedAtHalftime: state = .halftime
            case .endedAtShootout: state = .shootout
            default:
                if why == .finished {
                    clock.start()
                    recs.last?.open = true // reopen, baselines kept
                }
                timer.start()
                state = .playing
            }
        }

        func save() {
            recordLapBoundary()
            ctl.onSaveChosen()
            endMatch()
        }

        func discard() {
            ctl.onDiscardConfirmed()
            endMatch()
        }

        func appExit() {
            recordLapBoundary()
            ctl.onAppExit()
            endMatch()
        }

        func act() {
            let a = rng.intIn(0, 9)
            switch state {
            case .preMatch:
                if a <= 5 {
                    kickoff()
                } else if a == 6 {
                    toggleKnockout()
                } else if a == 7 {
                    scoreSetting = !scoreSetting
                    ctl.applyScoreEnabled(.bool(scoreSetting))
                } else if a == 8 {
                    halfLen = rng.intIn(1, 10)
                    ctl.applyHalfLength(sInt(halfLen))
                    if etLen > halfLen { etLen = halfLen } // a lower Half Length lowers the ET Length
                } else {
                    advance()
                }
            case .playing:
                if a <= 3 {
                    advance()
                } else if a <= 5 {
                    sideline()
                } else if a == 6 {
                    goal()
                } else if a == 7 {
                    toggleLock()
                } else if a == 8 || rng.intIn(0, 5) != 0 {
                    endHalf()
                } else {
                    appExit()
                }
            case .paused:
                if a <= 2 {
                    advance()
                } else if a == 3 {
                    onPitch(false)
                } else if a == 4 {
                    onPitch(true)
                } else if a == 5 {
                    if rng.intIn(0, 2) == 0 { stopTap() } else { onPitch(false) }
                } else if a <= 7 {
                    endHalf()
                } else if a == 8 {
                    goal()
                } else {
                    let b = rng.intIn(0, 5)
                    if b == 0 { appExit() } else if b <= 2 { toggleKnockout() } else { toggleLock() }
                }
            case .halftime:
                if a <= 3 {
                    advance()
                } else if a <= 7 {
                    nextKickoff()
                } else if a == 8 {
                    endMatchInBreak()
                } else if rng.intIn(0, 3) == 0 {
                    appExit()
                } else {
                    toggleLock()
                }
            case .fullTime:
                if a <= 1 { advance() } else if a <= 4 { extraTime() } else if a <= 7 { penalties() } else if a == 8 { endMatchInBreak() } else { appExit() }
            case .shootout:
                if a == 0 { advance() } else if a <= 6 { kick() } else if a == 7 { undoKick() } else if a == 8 { toggleLock() } else { endShootout() }
            case .summary:
                if a <= 3 { advance() } else if a <= 6 { leaveSummary(true) } else if a <= 8 { leaveSummary(false) } else { appExit() }
            case .saveMenu:
                if a <= 1 { advance() } else if a <= 5 { resume() } else if a <= 7 { save() } else if a == 8 { discard() } else { appExit() }
            }
        }

        // MARK: Checks

        func checkStats() throws {
            let all = ctl.periodStats()
            if all.count != recs.count { throw failure("periodStats size \(all.count), model \(recs.count)") }
            var sum: Int64 = 0
            for k in recs.indices {
                let p = recs[k]
                let s = all[k]
                let play = legacyPlaying(p)
                sum += play
                if s.period != p.period { throw failure("periodStats[\(k)].period \(s.period), model \(p.period)") }
                if s.playingMs != play { throw failure("periodStats[\(k)].playingMs \(s.playingMs), legacy \(play)") }
                let avg: Int? = play > 0 && p.hrCount > 0 ? (2 * p.hrSum + p.hrCount) / (2 * p.hrCount) : nil
                if s.avgHr != avg { throw failure("periodStats[\(k)].avgHr \(ks(s.avgHr)), model \(ks(avg))") }
                let mx = play > 0 ? p.maxHr : nil
                if s.maxHr != mx { throw failure("periodStats[\(k)].maxHr \(ks(s.maxHr)), model \(ks(mx))") }
                let msp = play > 0 ? p.maxSpeed : nil
                if s.maxSpeedMps != msp { throw failure("periodStats[\(k)].maxSpeedMps \(ks(s.maxSpeedMps)), model \(ks(msp))") }
                if distVariant {
                    let e = p.open ? met.distanceM : p.endDist
                    var dist: Double?
                    if play > 0, let e, let b = p.beginDist { dist = e - b }
                    if s.distanceM != dist { throw failure("periodStats[\(k)].distanceM \(ks(s.distanceM)), d(end) - d(begin) \(ks(dist))") }
                }
            }
            let cur = recs.last.map { legacyPlaying($0) } ?? 0
            if ctl.periodPlayingMs() != cur { throw failure("periodPlayingMs \(ctl.periodPlayingMs()), legacy \(cur)") }
            let tot = ctl.totalPlayingMs()
            if state == .preMatch {
                if tot != nil { throw failure("totalPlayingMs \(ks(tot)) in PreMatch, expected nil") }
            } else if tot == nil || tot != sum {
                throw failure("totalPlayingMs \(ks(tot)), legacy \(sum)")
            }
        }

        func checkLaps() throws {
            let got = rec.factsAtLapClose.map { Lap(period: $0?.period, stoppageSec: $0?.stoppageSec) }
            if got != expLaps { throw failure("closedLaps \(got), expected \(expLaps)") }
        }

        func verify() throws {
            if ctl.getState() != state { throw failure("state differs from the intents") }
            if ctl.getPeriod() != period { throw failure("period, model \(period)") }
            if ctl.clockMs() != clock.valueMs() { throw failure("clockMs \(ctl.clockMs()), model \(clock.valueMs())") }
            if ctl.isLocked() != locked { throw failure("locked \(ctl.isLocked()), model \(locked)") }
            if alr.endOfHalfCount != expEndOfHalf || alr.goalTickCount != expGoalTick || alr.shootoutDecidedCount != expDecided {
                throw failure(
                    "alerts endOfHalf/goalTick/decided \(alr.endOfHalfCount)/\(alr.goalTickCount)/" +
                        "\(alr.shootoutDecidedCount), expected \(expEndOfHalf)/\(expGoalTick)/\(expDecided)"
                )
            }
            try checkStats()
            try checkLaps()
        }

        func run() throws {
            try verify()
            step = 1
            while step <= MatchControllerPlayingTimeEquivalencePropertyTests.traceSteps {
                act()
                try verify()
                step += 1
            }
        }
    }

    private func runRange(_ dist: Bool, _ from: Int) {
        var errors: [String] = []
        let to = from + Self.tracesPerTest
        for i in from..<to {
            do {
                try EqTrace(Self.seedBase + i, dist).run()
            } catch {
                // Detail for the first few.
                errors.append(errors.count < 3 ? "\(error)" : "seed \(Self.seedBase + i) failed")
            }
        }
        if !errors.isEmpty {
            XCTFail(
                "seeds \(Self.seedBase + from)...\(Self.seedBase + to - 1) dist \(dist): \(errors.count) failing traces\n" +
                    errors.joined(separator: "\n")
            )
        }
    }

    // MARK: - Playing Time, HR, speed, states, laps, alerts (distance free)

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.1, 3.2, 3.4, 3.6, 3.9, 3.11, 3.12 (in-match-focus-loss-hardening)**
    func testPlayingTimeEquivalenceA() { runRange(false, 0) }
    func testPlayingTimeEquivalenceB() { runRange(false, Self.tracesPerTest) }
    func testPlayingTimeEquivalenceC() { runRange(false, 2 * Self.tracesPerTest) }
    func testPlayingTimeEquivalenceD() { runRange(false, 3 * Self.tracesPerTest) }
    func testPlayingTimeEquivalenceE() { runRange(false, 4 * Self.tracesPerTest) }

    // MARK: - Distance variant: distance moves only while the legacy timer runs

    // Feature: in-match-focus-loss-hardening, Property 9: Preservation - Playing Time equal to today's
    // Feature: in-match-focus-loss-hardening, Property 10: Preservation - Existing match behaviour
    // **Validates: Requirements 3.5, 3.12 (in-match-focus-loss-hardening)**
    func testPlayingTimeDistanceEquivalenceA() { runRange(true, 5 * Self.tracesPerTest) }
    func testPlayingTimeDistanceEquivalenceB() { runRange(true, 6 * Self.tracesPerTest) }
    func testPlayingTimeDistanceEquivalenceC() { runRange(true, 7 * Self.tracesPerTest) }
    func testPlayingTimeDistanceEquivalenceD() { runRange(true, 8 * Self.tracesPerTest) }
    func testPlayingTimeDistanceEquivalenceE() { runRange(true, 9 * Self.tracesPerTest) }
}
