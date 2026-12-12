// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP8Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias EndReason = MatchState.EndReason
private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerP8Test.mc.
// Feature: futbol-activity-tracker, Property 8: Resume after last End Half continues the clock
//
// For any clock value c at End Half in the last Period, after Resume the clock reads c and then
// advances with time, the Period is unchanged and the recorder is started; periodStats() keeps
// one entry per Period with the reopened Period's playingMs. End Match in Halftime followed by
// Resume returns to Halftime with the clock frozen, one start(), no addLap, GPS off and the
// halftime timer continuing. Final Save closes Periods 1...N in order.
// Same seeds and draw order as the Garmin test (a failed check throws instead of returning false).
// Re-expressed: `closedLaps[j][0]` is `factsAtLapClose[j].period`.
// **Validates: Requirements 6.7, 6.8, 6.10**
final class MatchControllerP8Tests: XCTestCase {
    private final class Run {
        var seed: Int!
        init(_ seed: Int) {
            self.seed = seed
        }
        convenience init(seed: Int) {
            self.init(seed)
        }
        lazy var rng = Prng(seed)
        lazy var r = ControllerRig(startMs: rng.intIn(0, 1000000).toLong())
        lazy var stepNo = 0
        lazy var op = "init"
        lazy var mState = Id.preMatch
        lazy var mReason: EndReason? = nil
        lazy var mPeriod = 0
        lazy var mClock = Int64(0)
        lazy var mRunning = false
        lazy var mPlay = Int64(0)
        lazy var numPeriods = 1

        func fail(_ msg: String) -> Void { return fail("Property 8 failed: seed \(ks(seed)), step \(ks(stepNo)) (\(ks(op))): \(ks(msg))") }

        func begin(_ o: String) {
            stepNo += 1
            op = o
        }

        func compare() {
            var c = r.ctl
            if c.getState() != mState { fail("state \(ks(c.getState())) != model \(ks(mState))") }
            if c.getPeriod() != mPeriod { fail("period \(ks(c.getPeriod())) != model \(ks(mPeriod))") }
            if c.clockMs() != mClock { fail("clockMs \(ks(c.clockMs())) != model \(ks(mClock))") }
            if c.periodPlayingMs() != mPlay { fail("periodPlayingMs \(ks(c.periodPlayingMs())) != model \(ks(mPlay))") }
            if ((mState == Id.summary || mState == Id.saveMenu) && c.endReason() != mReason) {
                fail("endReason \(ks(c.endReason())) != model \(ks(mReason))")
            }
        }

        func advance(_ ms: Int64) {
            begin("advance \(ks(ms))")
            r.time.advance(ms)
            if mRunning { mClock += ms }
            if mState == Id.playing { mPlay += ms }
            compare()
        }

        func genAdvance() -> Int64 {
            var kind = rng.intIn(0, 3)
            if kind == 0 { return rng.intIn(0, 1000).toLong() }
            if kind == 3 { return rng.intIn(0, 30 * 60000).toLong() }
            return rng.intIn(0, 5 * 60000).toLong()
        }

        func playPhase(_ steps: Int) {
            var c = r.ctl
            for i in 0..<steps {
                var k = rng.intIn(0, 9)
                if (k < 2) {
                    begin("button")
                    c.onButton()
                    mState = ((mState == Id.playing) ? Id.paused : Id.playing)
                    compare()
                } else if (k < 3) {
                    begin("resumeTap")
                    c.onResumeTapped()
                    if mState == Id.paused { mState = Id.playing }
                    compare()
                } else if (k < 4) {
                    begin("tick")
                    c.tick()
                    compare()
                } else if (k < 5 && mState == Id.paused && rng.intIn(0, 2) == 0) {
                    stopAndResume()
                } else {
                    advance(genAdvance())
                }
            }
        }

        func stopAndResume() {
            var c = r.ctl
            begin("stopTap")
            c.onStopTapped()
            mState = Id.summary
            mReason = EndReason.stopped
            compare()
            advance(genAdvance())
            begin("summaryDone")
            c.onSummaryDone()
            mState = Id.saveMenu
            compare()
            advance(genAdvance())
            begin("resumeChosen (STOPPED)")
            c.onResumeChosen()
            mState = Id.playing
            mReason = nil
            compare()
        }

        func endHalf() {
            begin("endHalf from \(ks(mState))")
            r.ctl.onEndHalfConfirmed()
            mRunning = false
            if (mPeriod < numPeriods) {
                mState = Id.halftime
            } else {
                mState = Id.summary
                mReason = EndReason.finished
            }
            compare()
        }

        func checkStats(_ n: Int) {
            var all = r.ctl.periodStats()
            if all.count != n { fail("periodStats size \(ks(all.count)) != \(ks(n))") }
            var last = all[n - 1]
            if last.period != mPeriod { fail("last periodStats period \(ks(last.period)) != \(ks(mPeriod))") }
            if last.playingMs != mPlay { fail("last periodStats playingMs \(ks(last.playingMs)) != model \(ks(mPlay))") }
        }

        func resumeAfterLastEndHalf() {
            var c = r.ctl
            var frozen = mClock
            var playBefore = mPlay
            var laps = r.rec.count("addLap")
            checkStats(numPeriods)
            advance(genAdvance())
            begin("summaryDone (FINISHED)")
            c.onSummaryDone()
            mState = Id.saveMenu
            compare()
            advance(genAdvance())
            if (rng.intIn(0, 3) == 0) {
                begin("failed save")
                r.rec.failSave = true
                var ok = c.onSaveChosen()
                r.rec.failSave = false
                if ok { fail("save returned true with failSave") }
                compare()
                advance(genAdvance())
            }
            if c.clockMs() != frozen { fail("clock Summary.contains(moved)/SaveMenu: \(ks(c.clockMs())) != \(ks(frozen))") }
            begin("resumeChosen (FINISHED)")
            c.onResumeChosen()
            mState = Id.playing
            mReason = nil
            mRunning = true
            compare()
            if c.clockMs() != frozen { fail("clock after Resume \(ks(c.clockMs())) != frozen \(ks(frozen))") }
            if c.getPeriod() != numPeriods { fail("period after Resume \(ks(c.getPeriod())) != \(ks(numPeriods))") }
            if c.endReason() != nil { fail("endReason not cleared after Resume") }
            if !r.rec.started { fail("recorder not started after Resume") }
            if r.rec.count("addLap") != laps { fail("addLap called on Resume") }
            if mPlay != playBefore { fail("model playing time changed") }
            checkStats(numPeriods)
            var ms = rng.intIn(1, 10 * 60000).toLong()
            advance(ms)
            if c.clockMs() != frozen + ms { fail("clock after Resume+\(ks(ms)) is \(ks(c.clockMs())), expected \(ks(frozen + ms))") }
            if (c.periodPlayingMs() != playBefore + ms) {
                fail("playingMs after Resume+\(ks(ms)) is \(ks(c.periodPlayingMs())), expected \(ks(playBefore + ms))")
            }
            checkStats(numPeriods)
        }

        func endMatchAndResume() {
            var c = r.ctl
            var frozen = mClock
            var ht = c.halftimeMs()
            var laps = r.rec.count("addLap")
            var starts = r.rec.count("start")
            begin("endMatch")
            c.onEndMatchConfirmed()
            mState = Id.summary
            mReason = EndReason.endedAtHalftime
            compare()
            checkStats(mPeriod)
            advance(genAdvance())
            if c.halftimeMs() != Int64(0) { fail("halftimeMs \(ks(c.halftimeMs())) outside Halftime") }
            begin("summaryDone (ENDED_AT_HALFTIME)")
            c.onSummaryDone()
            mState = Id.saveMenu
            compare()
            advance(genAdvance())
            begin("resumeChosen (ENDED_AT_HALFTIME)")
            c.onResumeChosen()
            mState = Id.halftime
            mReason = nil
            compare()
            checkStats(mPeriod)
            if (c.clockMs() != frozen || c.endReason() != nil) {
                fail("after Resume: clock \(ks(c.clockMs())) (frozen \(ks(frozen))), endReason \(ks(c.endReason()))")
            }
            if (!r.rec.started || r.rec.count("start") != starts + 1 || r.rec.count("addLap") != laps) {
                fail("recorder started=\(ks(r.rec.started)), start +\(ks(r.rec.count("start") - starts)), addLap +" +
                    "\(ks(r.rec.count("addLap") - laps)) on (Resume, Halftime) (expected started, +1, +0)")
            }
            if r.gps.enabled { fail("GPS on after (Resume, Halftime)") }
            if c.halftimeMs() != ht { fail("halftimeMs after Resume \(ks(c.halftimeMs())) != \(ks(ht)) at End Match") }
            var ms = rng.intIn(1, 5 * 60000).toLong()
            advance(ms)
            if c.halftimeMs() != ht + ms { fail("halftimeMs after Resume+\(ks(ms)) is \(ks(c.halftimeMs())), expected \(ks(ht + ms))") }
        }

        func run() {
            var c = r.ctl
            numPeriods = rng.intIn(1, 4)
            begin("numPeriods \(ks(numPeriods))")
            if !c.applyNumPeriods(numPeriods) { fail("PreMatch.contains(rejected)") }
            c.applyHalfLength(rng.intIn(1, 60))
            begin("kickoff")
            c.onButton()
            mState = Id.playing
            mPeriod = 1
            mRunning = true
            compare()
            for p in 1...numPeriods {
                if (p > 1) {
                    advance(genAdvance())
                    if rng.intIn(0, 1) == 0 { endMatchAndResume() }
                    begin("button (next Period)")
                    c.onButton()
                    mState = Id.playing
                    mPeriod = p
                    mClock = 0
                    mRunning = true
                    mPlay = 0
                    compare()
                }
                playPhase(rng.intIn(1, 12))
                endHalf()
            }
            var rounds = rng.intIn(1, 3)
            for i in 0..<rounds {
                resumeAfterLastEndHalf()
                playPhase(rng.intIn(0, 10))
                endHalf()
            }
            begin("summaryDone + save")
            c.onSummaryDone()
            mState = Id.saveMenu
            compare()
            checkStats(numPeriods)
            if !c.onSaveChosen() { fail("save failed") }
            var laps = r.rec.factsAtLapClose
            if laps.count != numPeriods { fail("closed laps \(ks(laps.count)) != \(ks(numPeriods))") }
            for j in laps.indices {
                if laps[j]?.period != j + 1 { fail("lap \(ks(j)) period \(ks(laps[j]?.period)) != \(ks(j + 1))") }
            }
            if (r.rec.count("addLap") != numPeriods - 1) {
                fail("addLap count \(ks(r.rec.count("addLap"))) != \(ks(numPeriods - 1))")
            }
        }
    }



    private func run(_ from: Int, _ count: Int) {
        for itv in from..<from + count { Run(SEED + itv).run() }
    }

        func testResumeAfterLastEndHalfSeeds0() { run(0, ITERATIONS_PER_TEST) }

        func testResumeAfterLastEndHalfSeeds1() { run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testResumeAfterLastEndHalfSeeds2() { run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }

        func testResumeAfterLastEndHalfSeeds3() { run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST) }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS_PER_TEST = 25
private let SEED = 88000

