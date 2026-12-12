// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerEndHalfOutcomePropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerEndHalfOutcomePropertyTest.mc.
// Feature: extra-time-and-penalties, Property 4: End-half outcome
//
// Random Score tracking and Knockout at kickoff; each Period kicks off, takes random steps,
// toggles Knockout at random and ends with End half. The outcome matches the reference rule
// with Knockout as $0 is at the call. After FULL_TIME at p == n, Extra time or End match.
// **Validates: Requirements 1.1, 1.2, 1.9, 1.10, 1.11, 2.3, 10.1 (extra-time-and-penalties)**
//
// The four Garmin watchdog splits are four seed ranges in one test (each keeps its coverage
// check and forced Extra time seed).
final class MatchControllerEndHalfOutcomePropertyTests: XCTestCase {


    private final class EhRun {


        var seed: Int!


        var forceEt: Bool!


        init(_ seed: Int, _ forceEt: Bool) {


            self.seed = seed


            self.forceEt = forceEt


            kotlinInit()
        }


        convenience init(seed: Int, forceEt: Bool) {


            self.init(seed, forceEt)


        }
        lazy var rng = Prng(seed)
        lazy var r = ControllerRig()
        lazy var ctl = r.ctl
        lazy var step = 0
        var ko: Bool!
        var score: Bool!
        lazy var sawEtOffer = false
        lazy var sawP4FullTime = false

        func kotlinInit() {
            score = rng.next() % 2 == 0
            ko = rng.next() % 2 == 0
            ctl.applyScoreEnabled(score)
            ctl.applyKnockout(ko)
        }

        func fail(_ msg: String) -> Void { return fail("seed \(ks(seed)) step \(ks(step)) ko \(ks(ko)) score \(ks(score)): \(ks(msg))") }

        func toggleKo() {
            if (rng.next() % 2 == 0) {
                ko = !ko
                if !ctl.applyKnockout(ko) { fail("applyKnockout \(ks(ko))") }
            }
        }

        func randomSteps() {
            var steps = rng.next() % 5
            for i in 0..<steps {
                step += 1
                var a = rng.next() % 4
                if (a <= 1) {
                    r.time.advance(Int64(1000) * (rng.next() % 600))
                    ctl.tick()
                } else if (a == 2) {
                    ctl.onButton()
                } else {
                    ctl.onGoal(rng.next() % 2 == 0)
                }
                var st = ctl.getState()
                if st != Id.playing && st != Id.paused { fail("left Playing/Paused \(ks(st))") }
            }
        }

        func playPeriod(_ p: Int) -> Id {
            step += 1
            if rng.next() % 4 == 0 { toggleKo() }
            ctl.onButton()
            if ctl.getState() != Id.playing || ctl.getPeriod() != p { fail("kickoff P\(ks(p)) state \(ks(ctl.getState())) period \(ks(ctl.getPeriod()))") }
            randomSteps()
            toggleKo()
            if (forceEt && p == N && !ko) {
                ko = true
                ctl.applyKnockout(true)
            }
            step += 1
            var laps = r.rec.count("addLap")
            var disables = r.gps.disableCalls
            ctl.onEndHalfConfirmed()
            var want = ((p == N + 2 || (p == N && ko)) ? Id.fullTime : ((p == N) ? Id.summary : Id.halftime))
            var st = ctl.getState()
            if st != want { fail("End half P\(ks(p)) state \(ks(st)) expected \(ks(want))") }
            if ctl.getPeriod() != p { fail("period after End half \(ks(ctl.getPeriod()))") }
            if r.rec.count("addLap") != laps { fail("addLap at End half P\(ks(p))") }
            if (st == Id.fullTime) {
                if r.gps.enabled || r.gps.disableCalls != disables + 1 { fail("FULL_TIME.contains(GPS) \(ks(r.gps.enabled)) \(ks(r.gps.disableCalls))") }
                if !r.rec.started { fail("Session timer FULL_TIME.contains(stopped)") }
                if ctl.offersExtraTime() != (p == N) { fail("offersExtraTime \(ks(ctl.offersExtraTime())) at P\(ks(p))") }
                if ctl.breakKind() != Periods.BreakKind.breakFullTime { fail("breakKind \(ks(ctl.breakKind()))") }
            } else if (st == Id.summary && ctl.endReason() != MatchState.EndReason.finished) {
                fail("endReason \(ks(ctl.endReason()))")
            } else if (ctl.offersExtraTime()) {
                fail("offersExtraTime outside FULL_TIME")
            }
            return st
        }

        func endMatch() {
            step += 1
            ctl.onEndMatchConfirmed()
            if (ctl.getState() != Id.summary || ctl.endReason() != MatchState.EndReason.finished) {
                fail("End match state \(ks(ctl.getState())) reason \(ks(ctl.endReason()))")
            }
        }

        func run() {
            if ctl.numPeriods() != N { fail("numPeriods \(ks(ctl.numPeriods()))") }
            for p in 1...N + 2 {
                var st = playPeriod(p)
                if st == Id.summary { return }
                if st != Id.fullTime { continue }
                if (p == N + 2) {
                    sawP4FullTime = true
                    step += 1
                    ctl.onExtraTimeChosen() // ignored after the 2nd ET Half
                    if ctl.getState() != Id.fullTime || ctl.getPeriod() != p { fail("Extra time accepted after P\(ks(p))") }
                    endMatch()
                    return
                }
                sawEtOffer = true
                if (rng.next() % 2 == 0 && !forceEt) {
                    endMatch()
                    return
                }
                step += 1
                ctl.onExtraTimeChosen()
                if ctl.getState() != Id.halftime || ctl.getPeriod() != p { fail("Extra time not accepted after P\(ks(p))") }
            }
            fail("loop ended without Summary")
        }
    }

    private func runRange(_ from: Int, _ to: Int) {
        var etOffer = false
        var p4 = false
        for i in from..<to {
            var r = EhRun(SEED_BASE + i, i == from)
            r.run()
            etOffer = etOffer || r.sawEtOffer
            p4 = p4 || r.sawP4FullTime
        }
        assertTrue(etOffer && p4, "seeds \(ks(from))..\(ks(to)) coverage: etOffer \(ks(etOffer)) p4 \(ks(p4))")
    }

        func testEndHalfOutcome() {
        runRange(0, 25)
        runRange(25, 50)
        runRange(50, 75)
        runRange(75, 100)
    }
}

// Hoisted from the Kotlin companion object.

private let SEED_BASE = 54000
private let N = 2

