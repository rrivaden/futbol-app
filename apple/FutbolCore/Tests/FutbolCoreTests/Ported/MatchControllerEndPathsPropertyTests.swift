// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerEndPathsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerEndPathsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 13: Every end path freezes Elapsed and Resume round-trips
//
// One iteration drives a Match to one end path (seed index mod 7): 0 Stop (STOPPED), 1 End half
// on the last regulation half with Knockout off (FINISHED), 2 End FULL_TIME.contains(match) (FINISHED),
// 3 End regulation.contains(match) Halftime, the.contains(4) ET Break, ET.contains(5) Halftime (ENDED_AT_HALFTIME),
// 6 End shootout (ENDED_AT_SHOOTOUT). summaryElapsedMs() stays SUMMARY.contains(frozen) and SAVE_MENU;
// Resume returns to the right state; Elapsed is live again.
// **Validates: Requirements 1.3, 2.10, 6.5, 7.5-7.9, 11.5 (extra-time-and-penalties)**
final class MatchControllerEndPathsPropertyTests: XCTestCase {


    private final class EpRun {


        var seed: Int!


        var path: Int!


        init(_ seed: Int, _ path: Int) {


            self.seed = seed


            self.path = path


            kotlinInit()
        }


        convenience init(seed: Int, path: Int) {


            self.init(seed, path)


        }
        lazy var rng = Prng(seed)
        lazy var r = ControllerRig()
        lazy var ctl = r.ctl
        lazy var step = 0
        var halfLen: Int!
        var etLen: Int!
        lazy var bkAtEnd: Periods.BreakKind? = nil
        lazy var brkAtEnd = -Int64(1)

        func kotlinInit() {
            halfLen = rng.intIn(1, 45)
            etLen = rng.intIn(1, halfLen)
            ctl.applyHalfLength(halfLen)
            ctl.applyEtLength(etLen)
            ctl.applyScoreEnabled(rng.bool())
            ctl.applyKnockout(path != 1)
        }

        func fail(_ msg: String) -> Void { return fail("seed \(ks(seed)) path \(ks(path)) step \(ks(step)) state \(ks(ctl.getState())) period \(ks(ctl.getPeriod())): \(ks(msg))") }

        func advanceTick(_ maxSec: Int) {
            step += 1
            r.time.advance(Int64(1000) * (rng.next() % maxSec) + 1)
            ctl.tick()
        }

        func playPeriod() {
            if ctl.getState() == Id.halftime { advanceTick(600) }
            var p = ctl.getPeriod()
            ctl.onButton()
            if ctl.getState() != Id.playing || ctl.getPeriod() != p + 1 { fail("kickoff") }
            var n = rng.intIn(1, 4)
            for i in 0..<n {
                advanceTick(halfLen * 40)
                if rng.next() % 3 == 0 { ctl.onButton() }
                if ctl.scoreEnabled() && rng.bool() { ctl.onGoal(rng.bool()) }
            }
        }

        func endHalf(_ want: Id) {
            step += 1
            ctl.onEndHalfConfirmed()
            if ctl.getState() != want { fail("End half, want \(ks(want))") }
        }

        func toFullTime(_ withEt: Bool) {
            playPeriod()
            endHalf(Id.halftime)
            playPeriod()
            endHalf(Id.fullTime)
            if (withEt) {
                ctl.onExtraTimeChosen()
                if ctl.getState() != Id.halftime { fail("ET") }
                playPeriod()
                endHalf(Id.halftime)
                playPeriod()
                endHalf(Id.fullTime)
            }
        }

        func endInBreak() {
            advanceTick(600)
            bkAtEnd = ctl.breakKind()
            brkAtEnd = ctl.halftimeMs()
            ctl.onEndMatchConfirmed()
        }

        func reachEnd() {
            switch path {
                case 0:
                    var k = rng.intIn(1, 4)
                    for p in 1..<k {
                        playPeriod()
                        endHalf(((p == 2) ? Id.fullTime : Id.halftime))
                        if p == 2 { ctl.onExtraTimeChosen() }
                    }
                    playPeriod()
                    if ctl.getState() == Id.playing { ctl.onButton() }
                    ctl.onStopTapped()
                case 1:
                    playPeriod()
                    endHalf(Id.halftime)
                    playPeriod()
                    endHalf(Id.summary)
                case 2:
                    toFullTime(rng.bool())
                    advanceTick(300)
                    ctl.onEndMatchConfirmed()
                case 3:
                    playPeriod()
                    endHalf(Id.halftime)
                    endInBreak()
                case 4, 5:
                    toFullTime(false)
                    ctl.onExtraTimeChosen()
                    if ctl.getState() != Id.halftime { fail("ET Break") }
                    if (path == 5) {
                        playPeriod()
                        endHalf(Id.halftime)
                    }
                    endInBreak()
                default:
                    toFullTime(rng.bool())
                    ctl.onPenaltiesChosen()
                    if ctl.getState() != Id.shootout { fail("Penalties") }
                    var kicks = rng.next() % 12
                    for i in 0..<kicks {
                        step += 1
                        if rng.next() % 5 == 0 { ctl.onUndoKick() } else { ctl.onKick(rng.bool(), rng.bool()) }
                    }
                    ctl.onEndShootoutConfirmed()
            }
            if ctl.getState() != Id.summary { fail("no SUMMARY") }
        }

        func wantReason() -> EndReason { return { () in if (path == 0) {
            return EndReason.stopped
        } else if (path <= 2) {
            return EndReason.finished
        } else if (path == 6) {
            return EndReason.endedAtShootout
        } else {
            return EndReason.endedAtHalftime
        } }() }

        func holdFrozen(_ frozen: Int64?, _ what: String) {
            var n = rng.intIn(1, 4)
            for i in 0..<n {
                advanceTick(3600)
                var e = ctl.summaryElapsedMs()
                if e != frozen { fail("\(ks(what)): elapsed \(ks(e)) != frozen \(ks(frozen))") }
            }
        }

        func run() {
            reachEnd()
            var frozen = r.rec.elapsedMs()
            if frozen == nil || ctl.endReason() != wantReason() { fail("end reason \(ks(ctl.endReason()))") }
            var period = ctl.getPeriod()
            var clock = ctl.clockMs()
            var bk = bkAtEnd
            var brk = brkAtEnd
            var np = ctl.numPeriods()
            var sh = ctl.shootout()
            var kh = sh?.kicks(true) ?? -1
            var ka = sh?.kicks(false) ?? -1
            var ksz = sh?.size() ?? -1
            if ctl.summaryElapsedMs() != frozen { fail("SUMMARY elapsed") }
            holdFrozen(frozen, "SUMMARY")
            ctl.onSummaryDone()
            if ctl.getState() != Id.saveMenu { fail("SAVE_MENU") }
            holdFrozen(frozen, "SAVE_MENU")
            var calls = r.rec.calls.count
            var gpsCalls = r.gps.enableCalls + r.gps.disableCalls
            var reason = ctl.endReason()
            step += 1
            ctl.onResumeChosen()
            if ctl.getPeriod() != period || ctl.endReason() != nil { fail("Resume period \(ks(ctl.getPeriod())) / reason \(ks(ctl.endReason()))") }
            var st = ctl.getState()
            if (reason == EndReason.stopped || reason == EndReason.finished) {
                if st != Id.playing || !r.gps.enabled { fail("Resume not PLAYING with GPS on") }
                if reason == EndReason.finished && ctl.clockMs() != clock { fail("clock \(ks(ctl.clockMs())) != frozen \(ks(clock))") }
                var c0 = ctl.clockMs()
                var d = Int64(1000) + rng.next() % 60000
                r.time.advance(d)
                ctl.tick()
                if ctl.clockMs() != c0 + d { fail("clock not running") }
            } else if (reason == EndReason.endedAtHalftime) {
                if (st != Id.halftime || ctl.breakKind() != bk || ctl.halftimeMs() != brk || ctl.numPeriods() != np) {
                    fail("Resume HALFTIME kind \(ks(ctl.breakKind())) / \(ks(bk)) break \(ks(ctl.halftimeMs())) / \(ks(brk)) n \(ks(ctl.numPeriods())) / \(ks(np))")
                }
                var d2 = Int64(1000) + rng.next() % 60000
                r.time.advance(d2)
                ctl.tick()
                if ctl.halftimeMs() != brk + d2 { fail("Break timer not continuing") }
            } else {
                var sh2 = ctl.shootout()
                if (st != Id.shootout || sh2 == nil || sh2!.size() != ksz || sh2!.kicks(true) != kh || sh2!.kicks(false) != ka) {
                    fail("Resume SHOOTOUT kicks")
                }
            }
            if (reason == EndReason.endedAtHalftime || reason == EndReason.endedAtShootout) {
                if r.rec.calls.subList(calls, r.rec.calls.count) != ["start"] ||
                    r.gps.enableCalls + r.gps.disableCalls != gpsCalls
                 { fail("port calls on Resume") }
            }
            advanceTick(600)
            var live = ctl.summaryElapsedMs()
            var now = r.rec.elapsedMs()
            if live == nil || now == nil || live != now || live! <= frozen! { fail("elapsed not live: \(ks(live)) vs \(ks(now)) frozen \(ks(frozen))") }
        }
    }

        func testEndPaths() {
        for i in 0..<ITERATIONS { EpRun(SEED_BASE + i, i % PATHS).run() }
    }
}

// Hoisted from the Kotlin companion object.

private let SEED_BASE = 61300
private let PATHS = 7
private let ITERATIONS = 100

