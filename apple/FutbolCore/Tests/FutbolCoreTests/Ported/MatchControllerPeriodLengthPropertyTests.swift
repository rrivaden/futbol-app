// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerPeriodLengthPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerPeriodLengthPropertyTest.mc.
// Property 3 (extra-time-and-penalties task 5.2; Req 2.5, 2.6, 2.7, 2.9, 3.6). One iteration:
// random Half Length (1...60) and ET Length (1...Half Length; a lower Half Length lowers it),
// Knockout on, P1 -> Halftime -> P2 -> FULL_TIME -> Extra time -> ET1 -> ET Halftime -> ET2 ->
// FULL_TIME, with at most 6 random steps plus one forced crossing per Period. Each step
// advances the clock in whole seconds, toggles pause, or changes a length, then ticks and
// checks the model. Same seeds and draw order as the Garmin test.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose`; `rec.lapPeriod`,
// `rec.lapStoppageSec`, `rec.etLen`, `rec.halfLen` read `rec.facts`. The fake keeps no
// per-kind push count, so "setKnockoutFields pushes" is the updateFacts delta of a length change
// minus its one session push (applyHalfLength in a Session always pushes the session facts).
// The four Garmin watchdog splits (4 x 25 seeds) are one test.
// **Validates: Requirements 2.5, 2.6, 2.7, 2.9, 3.6 (extra-time-and-penalties)**
final class MatchControllerPeriodLengthPropertyTests: XCTestCase {
    private static let seedBase = 52000
    private static let n = 2 // default Number of Periods

    private final class PlRun {
        let seed: Int
        let r = ControllerRig()
        var ctl: MatchController { r.ctl }
        let rng: Prng
        var step = 0
        var h: Int // model Half Length (min)
        var e: Int // model ET Length (min), 1...Half Length
        var clock: Int64 = 0 // model clock (ms) in this Period
        var fired = false // model alert latch for this Period
        var expAlerts = 0
        var prevStopSec = 0
        private var n: Int { MatchControllerPeriodLengthPropertyTests.n }

        init(_ seed: Int) {
            self.seed = seed
            rng = Prng(seed)
            h = 1 + rng.next() % 60
            e = 1 + rng.next() % h
            ctl.applyHalfLength(sInt(h))
            ctl.applyEtLength(sInt(e))
            ctl.applyKnockout(.bool(true))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("seed \(seed) step \(step) h \(h) e \(e) clock \(clock): \(msg)")
        }

        func lenMs(_ p: Int) -> Int64 { Int64(p > n ? e : h) * 60000 }

        func advance(_ ms: Int64) {
            r.time.advance(ms)
            clock += ms
        }

        /// Advance to at least the Period Length plus 0...60 s.
        func crossAdvance(_ p: Int) {
            let l = lenMs(p)
            advance((clock < l ? l - clock : 0) + Int64(1000 * (rng.next() % 61)))
        }

        func check(_ p: Int) throws {
            let l = lenMs(p)
            if ctl.getPeriod() != p { throw failure("period \(ctl.getPeriod())") }
            if Int64(ctl.periodLengthMin()) * 60000 != l || ctl.periodLengthMs() != l {
                throw failure("periodLengthMin \(ctl.periodLengthMin())")
            }
            if ctl.clockMs() != clock { throw failure("clockMs \(ctl.clockMs())") }
            let due = ctl.getState() == .playing && clock >= l
            if ctl.endHalfDue() != due { throw failure("endHalfDue \(ctl.endHalfDue())") }
            let stop: Int64 = clock > l ? clock - l : 0
            if ctl.stoppageMs() != stop { throw failure("stoppageMs \(ctl.stoppageMs())") }
            if r.alr.endOfHalfCount != expAlerts { throw failure("alerts \(r.alr.endOfHalfCount) expected \(expAlerts)") }
        }

        func tickModel(_ p: Int) throws {
            let st = ctl.getState()
            ctl.tick()
            if !fired && clock >= lenMs(p) {
                fired = true
                expAlerts += 1
            }
            if ctl.getState() != st { throw failure("tick changed state") }
            try check(p)
        }

        func randomStep(_ p: Int) throws {
            let a = rng.next() % 10
            if a <= 5 {
                advance(Int64(1000 * (rng.next() % Int(lenMs(p) / 3000 + 1))))
            } else if a == 6 {
                let want: Id = ctl.getState() == .playing ? .paused : .playing
                ctl.onButton()
                if ctl.getState() != want { throw failure("pause toggle") }
            } else if a == 7 {
                let v = 1 + rng.next() % h
                if !ctl.applyEtLength(sInt(v)) { throw failure("applyEtLength \(v)") }
                e = v
                if p > n && Int64(v) * 60000 > clock { fired = false } // re-armed in an ET Half only
            } else if a == 8 {
                let v = 1 + rng.next() % 60
                if !ctl.applyHalfLength(sInt(v)) { throw failure("applyHalfLength \(v)") }
                h = v
                if p <= n && Int64(v) * 60000 > clock { fired = false } // re-armed in a Regulation Period only
                // A Half Length below the ET Length lowers the ET Length; in an ET Half that
                // re-arms the alert like applyEtLength.
                if e > v {
                    e = v
                    if p > n && Int64(v) * 60000 > clock { fired = false }
                }
            } else {
                crossAdvance(p)
            }
            try tickModel(p)
        }

        func playPeriod(_ p: Int) throws {
            ctl.onButton()
            clock = 0
            fired = false
            if ctl.getState() != .playing { throw failure("not PLAYING at start of P\(p)") }
            if p > 1 {
                let laps = r.rec.factsAtLapClose
                let last = laps.last ?? nil
                if laps.count != p - 1 || last?.period != p - 1 || last?.stoppageSec != prevStopSec {
                    throw failure("closed laps \(laps.map { "[\(ks($0?.period)), \(ks($0?.stoppageSec))]" })")
                }
            }
            try check(p)
            let startAlerts = expAlerts
            let steps = 1 + rng.next() % 6
            for _ in 0..<steps {
                step += 1
                try randomStep(p)
            }
            if expAlerts == startAlerts {
                step += 1
                crossAdvance(p)
                try tickModel(p)
            }
            step += 1
            let l = lenMs(p)
            prevStopSec = Int((clock > l ? clock - l : 0) / 1000)
            ctl.onEndHalfConfirmed()
            let want: Id = (p == 1 || p == 3) ? .halftime : .fullTime
            if ctl.getState() != want { throw failure("state after End half P\(p) \(ctl.getState())") }
            let f = r.rec.facts
            if f?.period != p || f?.stoppageSec != prevStopSec {
                throw failure("lap fields \(ks(f?.period)),\(ks(f?.stoppageSec)) expected \(prevStopSec)")
            }
            // No alert while the clock is stopped in the break.
            r.time.advance(5000)
            ctl.tick()
            if r.alr.endOfHalfCount != expAlerts { throw failure("alert in break") }
        }

        func run() throws {
            if ctl.numPeriods() != n { throw failure("numPeriods \(ctl.numPeriods())") }
            for p in 1...4 {
                if p == 3 {
                    ctl.onExtraTimeChosen()
                    if ctl.getState() != .halftime { throw failure("Extra time not accepted") }
                }
                try playPeriod(p)
            }
        }

        /// Knockout pushes made by one applyHalfLength call in a Session (its delta minus the session push).
        func koPushesOf(_ action: () -> Bool) -> (ok: Bool, ko: Int) {
            let before = r.rec.updateFactsCount
            let ok = action()
            return (ok, r.rec.updateFactsCount - before - 1)
        }
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    func testPeriodLengthRulesClock() {
        var failures: [String] = []
        for i in 0..<100 {
            do {
                try PlRun(Self.seedBase + i).run()
            } catch {
                failures.append("\(error)")
            }
        }
        XCTAssertTrue(failures.isEmpty, "\(failures.count) failing seeds: \(failures.prefix(3))")
    }

    /// Half Length 20, ET Length 15, Knockout on, both Regulation Periods to 20:00, Extra time, ET1 kickoff.
    private func etRun() -> PlRun {
        let r = PlRun(Self.seedBase)
        let c = r.ctl
        c.applyHalfLength(sInt(20))
        c.applyEtLength(sInt(15))
        c.applyKnockout(.bool(true))
        for _ in 1...2 {
            c.onButton()
            r.r.time.advance(20 * 60000)
            c.tick()
            c.onEndHalfConfirmed()
        }
        c.onExtraTimeChosen()
        c.onButton()
        return r
    }

    // Lowering the Half Length below the ET Length during an ET Half lowers the Period Length at
    // once and pushes et_length; the alert follows the applyEtLength rule. Raising the Half
    // Length leaves the ET Length.
    func testHalfLengthLowersEtLengthInEtHalf() {
        let r = etRun()
        let c = r.ctl
        XCTAssertTrue(c.getState() == .playing && c.getPeriod() == 3, "not in ET1: state \(c.getState()) period \(c.getPeriod())")
        XCTAssertTrue(c.periodLengthMin() == 15, "ET1 length \(c.periodLengthMin())")
        let alerts = r.r.alr.endOfHalfCount
        r.r.time.advance(5 * 60000)
        c.tick()
        let (ok10, ko10) = r.koPushesOf { c.applyHalfLength(sInt(10)) }
        XCTAssertTrue(ok10, "applyHalfLength(10) rejected")
        XCTAssertTrue(r.r.settings.etLength() == 10, "etLength \(r.r.settings.etLength()) != 10")
        XCTAssertTrue(c.periodLengthMin() == 10, "periodLengthMin \(c.periodLengthMin()) != 10")
        XCTAssertTrue(
            r.r.rec.facts?.etLen == 10 && ko10 == 1,
            "et_length \(ks(r.r.rec.facts?.etLen)) != 10 after the Half Length change (ko pushes \(ko10))"
        )
        XCTAssertTrue(r.r.alr.endOfHalfCount == alerts, "alert before 10:00")
        r.r.time.advance(5 * 60000) // 10:00
        c.tick()
        XCTAssertTrue(r.r.alr.endOfHalfCount == alerts + 1, "no alert at the lowered length 10:00")
        XCTAssertTrue(c.endHalfDue(), "endHalfDue false at 10:00")
        // Below the clock after the alert: Stoppage against 8:00, no new alert.
        XCTAssertTrue(c.applyHalfLength(sInt(8)), "applyHalfLength(8) rejected")
        r.r.time.advance(1000)
        c.tick()
        XCTAssertTrue(r.r.alr.endOfHalfCount == alerts + 1, "alert fired again below the clock")
        XCTAssertTrue(c.periodLengthMin() == 8, "periodLengthMin \(c.periodLengthMin()) != 8")
        XCTAssertTrue(c.stoppageMs() == 2 * 60000 + 1000, "stoppageMs \(c.stoppageMs())")
        XCTAssertTrue(r.r.rec.facts?.etLen == 8, "et_length \(ks(r.r.rec.facts?.etLen)) != 8")
        // Raising the Half Length: ET Length unchanged, no knockout push.
        let (ok30, ko30) = r.koPushesOf { c.applyHalfLength(sInt(30)) }
        XCTAssertTrue(ok30, "applyHalfLength(30) rejected")
        XCTAssertTrue(c.periodLengthMin() == 8 && r.r.settings.etLength() == 8, "raise changed ET: \(c.periodLengthMin())")
        XCTAssertTrue(ko30 == 0, "raise pushed knockout fields")
        // A Half Length at or above the ET Length: no knockout push.
        let (ok8, ko8) = r.koPushesOf { c.applyHalfLength(sInt(8)) }
        XCTAssertTrue(ok8, "applyHalfLength(8) rejected")
        XCTAssertTrue(ko8 == 0, "Half Length 8 pushed knockout fields")
    }

    // Before the alert fired, a Half Length lowered below the clock in an ET Half makes the next
    // tick fire the alert once; the 2nd ET Half then uses the lowered length too.
    func testHalfLengthBelowClockInEtHalf() {
        let r = etRun()
        let c = r.ctl
        let alerts = r.r.alr.endOfHalfCount
        r.r.time.advance(3 * 60000)
        c.tick()
        XCTAssertTrue(c.applyHalfLength(sInt(2)), "applyHalfLength(2) rejected")
        XCTAssertTrue(c.periodLengthMin() == 2, "periodLengthMin \(c.periodLengthMin()) != 2")
        c.tick()
        c.tick()
        XCTAssertTrue(r.r.alr.endOfHalfCount == alerts + 1, "alerts \(r.r.alr.endOfHalfCount - alerts) != 1")
        c.onEndHalfConfirmed()
        c.onButton() // 2nd ET Half
        XCTAssertTrue(c.getPeriod() == 4 && c.periodLengthMin() == 2, "ET2 period \(c.getPeriod()) length \(c.periodLengthMin())")
        r.r.time.advance(2 * 60000)
        c.tick()
        XCTAssertTrue(r.r.alr.endOfHalfCount == alerts + 2, "no ET2 alert at 2:00")
        XCTAssertTrue(r.r.rec.facts?.etLen == 2, "et_length \(ks(r.r.rec.facts?.etLen)) != 2")
    }

    // In a Regulation Period, a Half Length below the ET Length lowers the ET Length for later ET
    // Halves; et_length stays 0 (no ET Half played yet) and the Regulation alert rule is unchanged.
    func testHalfLengthLowersEtLengthInRegulation() {
        let r = PlRun(Self.seedBase)
        let c = r.ctl
        c.applyHalfLength(sInt(20))
        c.applyEtLength(sInt(15))
        c.applyKnockout(.bool(true))
        c.onButton()
        r.r.time.advance(5 * 60000)
        c.tick()
        let (ok, ko) = r.koPushesOf { c.applyHalfLength(sInt(10)) }
        XCTAssertTrue(ok, "applyHalfLength(10) rejected")
        XCTAssertTrue(c.periodLengthMin() == 10, "P1 length \(c.periodLengthMin())")
        XCTAssertTrue(r.r.settings.etLength() == 10, "etLength \(r.r.settings.etLength())")
        XCTAssertTrue(
            r.r.rec.facts?.etLen == MatchFacts.etNotPlayed && ko == 1,
            "et_length \(ks(r.r.rec.facts?.etLen)) pushes \(ko)"
        )
        XCTAssertTrue(r.r.rec.facts?.halfLen == 10, "half_length \(ks(r.r.rec.facts?.halfLen))")
        r.r.time.advance(5 * 60000)
        c.tick()
        XCTAssertTrue(r.r.alr.endOfHalfCount == 1, "no P1 alert at 10:00")
    }
}
