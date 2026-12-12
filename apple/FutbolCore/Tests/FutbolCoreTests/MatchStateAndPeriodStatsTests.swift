// Ports of garmin/test/MatchStateTest.mc, MatchStateLastPeriodPropertyTest.mc,
// PeriodStatsSanityTest.mc and PeriodStatsPropertyTest.mc (written from the Monkey C, which has
// no Android_Core port).
import XCTest
@testable import FutbolCore

final class MatchStateTests: XCTestCase {
    // matchStateAllowsTableMatchesDiagram, plus the new-platform rule: RESUME not while LOST.
    func testAllowsTableMatchesDiagram() {
        let t = true, f = false
        let expected: [[Bool]] = [
            [t, f, f, f, f, f, f, f, f, f, f, f, f, f, f, f], // PRE_MATCH
            [t, f, f, t, f, f, f, f, t, t, f, f, f, f, f, f], // PLAYING
            [t, t, t, t, f, f, f, f, t, t, f, f, f, f, f, f], // PAUSED
            [t, f, f, f, f, f, f, f, f, f, t, f, f, f, f, f], // HALFTIME
            [t, f, f, f, t, f, f, f, f, f, f, f, f, f, f, f], // SUMMARY
            [f, f, f, f, f, t, t, t, f, f, f, f, f, f, f, f], // SAVE_MENU
            [f, f, f, f, f, f, f, f, f, f, t, t, t, f, f, f], // FULL_TIME
            [f, f, f, f, f, f, f, f, f, f, f, f, f, t, t, t], // SHOOTOUT
        ]
        for s in MatchState.Id.allCases {
            for i in MatchState.Intent.allCases {
                XCTAssertEqual(MatchState.allows(s, i), expected[s.rawValue][i.rawValue], "allows(\(s.garminName), \(i.garminName))")
            }
        }
        XCTAssertFalse(MatchState.allows(.saveMenu, .resume, endReason: .lost))
        XCTAssertTrue(MatchState.allows(.saveMenu, .save, endReason: .lost))
        XCTAssertTrue(MatchState.allows(.saveMenu, .discard, endReason: .lost))
        XCTAssertEqual(MatchState.EndReason.lost.rawValue, 4, "LOST appended last")
        XCTAssertEqual(MatchState.Id(garminName: "SAVE_MENU"), .saveMenu)
    }
}

// Feature: match-clock-and-labels-fix, Property 1: Full time in the last regulation half (C3)
// isLastPeriod(p, n) is p == n; for controllers reached by random intents, isLastPeriod() agrees
// with the pure function at every step and End Half enters SUMMARY(FINISHED) exactly when it is
// true (Knockout off), HALFTIME otherwise.
// **Validates: Requirements 2.4, 2.5, 3.1, 3.2**
final class MatchStateLastPeriodPropertyTests: XCTestCase {
    private let iterations = 100
    private let seedBase = 41_000

    func testLastPeriodTable() {
        for n in 1...4 {
            for p in 1...6 { XCTAssertEqual(MatchState.isLastPeriod(p, n), p == n, "p \(p) n \(n)") }
        }
    }

    func testEndHalfOutcomeFollowsIsLastPeriod() {
        var runs = 0, finished = 0, halftimes = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let r = ControllerRig()
            r.ctl.applyNumPeriods(.int(Int32(rng.intIn(1, 4))))
            r.ctl.applyHalfLength(.int(Int32(rng.intIn(1, 5))))
            r.ctl.onButton()
            for step in 0..<40 {
                let c = r.ctl
                XCTAssertEqual(c.isLastPeriod(), MatchState.isLastPeriod(c.getPeriod(), c.numPeriods()), "seed=\(seed) step=\(step)")
                switch rng.intIn(0, 5) {
                case 0: r.run(Int64(rng.intIn(1, 400)) * 1000)
                case 1: if c.getState() == .playing || c.getState() == .paused { c.onButton() }
                case 2: c.applyNumPeriods(.int(Int32(rng.intIn(c.minNumPeriods(), 4))))
                case 3: c.onGoal(rng.bool())
                default:
                    if c.getState() == .playing || c.getState() == .paused {
                        let last = c.isLastPeriod()
                        c.onEndHalfConfirmed()
                        if last {
                            finished += 1
                            XCTAssertTrue(c.getState() == .summary && c.endReason() == .finished, "seed=\(seed) step=\(step): not FINISHED")
                        } else {
                            halftimes += 1
                            XCTAssertEqual(c.getState(), .halftime, "seed=\(seed) step=\(step)")
                        }
                    } else if c.getState() == .halftime {
                        c.onButton()
                    }
                }
                if c.getState() == .summary { break }
            }
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
        XCTAssertGreaterThan(finished, 0)
        XCTAssertGreaterThan(halftimes, 0)
    }
}

final class PeriodStatsSanityTests: XCTestCase {
    private func snap(_ d: Double?, _ hr: Int?, _ sp: Double?) -> MetricsSnapshot { MetricsSnapshot(distanceM: d, hr: hr, speedMps: sp) }

    // periodStatsSanityTest.
    func testPeriodStatsSanity() {
        let t = FakeTime(0)
        let a = PeriodStatsAccumulator(t)
        a.beginPeriod(1, snap(0, nil, nil))
        a.setPhase(true, false, snap(0, nil, nil))
        t.advance(1000)
        a.sample(snap(5, 100, 2), true)
        t.advance(1000)
        a.sample(snap(10, 151, 3.5), true)
        a.setPhase(false, false, snap(10, nil, nil))
        a.sample(snap(10, 200, 9), false)
        a.setPhase(true, false, snap(10, nil, nil))
        t.advance(1000)
        a.sample(snap(12, nil, nil), true)
        let live = a.current(snap(12, nil, nil), 4000)
        XCTAssertTrue(a.isOpen() && live.playingMs == 3000 && live.stoppageMs == 0)
        let p1 = a.endPeriod(snap(12, nil, nil), 70000, 1)
        XCTAssertEqual(p1, PeriodStats(period: 1, durationMs: 70000, stoppageMs: 10000, playingMs: 3000, distanceM: 12, avgHr: 126, maxHr: 151, maxSpeedMps: 3.5))
        XCTAssertTrue(!a.isOpen() && a.records().count == 1)
        // Playing time is clamped to the Match Clock.
        a.beginPeriod(2, snap(12, nil, nil))
        t.advance(7000)
        let p2 = a.endPeriod(snap(nil, nil, nil), 5000, 45)
        XCTAssertEqual(p2.playingMs, 5000)
        XCTAssertNil(p2.distanceM)
        XCTAssertNil(p2.avgHr)
        XCTAssertNil(p2.maxHr)
        XCTAssertNil(p2.maxSpeedMps)
        XCTAssertEqual(p2.stoppageMs, 0)
        a.setPhase(false, false, snap(nil, nil, nil))
        // Not On pitch throughout: all physical stats nil.
        a.beginPeriod(3, snap(50, nil, nil))
        t.advance(9000)
        let p3 = a.endPeriod(snap(60, 120, 1), 9000, 45)
        XCTAssertTrue(p3.playingMs == 0 && p3.distanceM == nil && p3.avgHr == nil)
        // Reopen continues the same record.
        a.beginPeriod(4, snap(60, nil, nil))
        a.setPhase(true, false, snap(60, nil, nil))
        t.advance(1000)
        a.sample(snap(61, 90, 1), true)
        a.setPhase(false, false, snap(61, nil, nil))
        a.endPeriod(snap(61, nil, nil), 2000, 45)
        a.reopen()
        a.setPhase(true, false, snap(61, nil, nil))
        t.advance(1000)
        a.sample(snap(62, 110, 4), true)
        let p4 = a.endPeriod(snap(62, nil, nil), 3000, 45)
        XCTAssertTrue(a.records().count == 4 && p4.period == 4 && p4.playingMs == 2000)
        XCTAssertTrue(p4.avgHr == 100 && p4.maxHr == 110 && p4.maxSpeedMps == 4)
        // No more than 4 records.
        a.beginPeriod(5, snap(62, nil, nil))
        t.advance(1000)
        a.endPeriod(snap(63, nil, nil), 1000, 45)
        XCTAssertTrue(a.records().count == 4 && !a.isOpen())
    }
}

// Feature: futbol-activity-tracker, Property: Per-Period stats are null, not zero, without data
// (garmin/test/PeriodStatsPropertyTest.mc): for random sample streams, playingMs <= duration,
// avgHr is the rounded mean of the On-pitch samples and maxHr/maxSpeed their maxima, all nil
// when nothing was played or no sample arrived, and distance is the on-pitch odometer.
final class PeriodStatsPropertyTests: XCTestCase {
    private let iterations = 200
    private let seedBase = 52_000

    func testPeriodStatsAgainstModel() {
        var runs = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let t = FakeTime(0)
            let a = PeriodStatsAccumulator(t)
            var dist = Double(rng.intIn(0, 100))
            a.beginPeriod(1, MetricsSnapshot(distanceM: dist))
            var onPitch = false, played: Int64 = 0, hrs: [Int] = [], speeds: [Double] = [], odo = 0.0, anyDist = true
            for _ in 0..<rng.intIn(0, 60) {
                if rng.intIn(0, 4) == 0 {
                    onPitch.toggle()
                    a.setPhase(onPitch, !onPitch, MetricsSnapshot(distanceM: dist))
                }
                let ms = Int64(rng.intIn(0, 5)) * 1000
                t.advance(ms)
                let delta = Double(rng.intIn(0, 10))
                dist += delta
                if onPitch { played += ms; odo += delta }
                let hr: Int? = rng.intIn(0, 3) == 0 ? nil : rng.intIn(60, 200)
                let sp: Double? = rng.intIn(0, 3) == 0 ? nil : Double(rng.intIn(0, 90)) / 10
                a.sample(MetricsSnapshot(distanceM: dist, hr: hr, speedMps: sp), onPitch)
                if onPitch { if let hr { hrs.append(hr) }; if let sp { speeds.append(sp) } }
            }
            let clock = played + Int64(rng.intIn(0, 3)) * 1000
            let last = rng.intIn(0, 5) == 0 ? nil : dist
            if last == nil { anyDist = false }
            let s = a.endPeriod(MetricsSnapshot(distanceM: last), clock, 45)
            let msg = "seed=\(seed)"
            XCTAssertLessThanOrEqual(s.playingMs, s.durationMs, msg)
            XCTAssertEqual(s.playingMs, min(played, clock), msg)
            if s.playingMs == 0 {
                XCTAssertTrue(s.avgHr == nil && s.maxHr == nil && s.maxSpeedMps == nil && s.distanceM == nil, msg)
            } else {
                XCTAssertEqual(s.avgHr, hrs.isEmpty ? nil : Int((2 * hrs.reduce(0, +) + hrs.count) / (2 * hrs.count)), msg)
                XCTAssertEqual(s.maxHr, hrs.max(), msg)
                XCTAssertEqual(s.maxSpeedMps, speeds.max(), msg)
                if anyDist { XCTAssertEqual(s.distanceM ?? -1, odo, accuracy: 0.001, msg) } else { XCTAssertNil(s.distanceM, msg) }
            }
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
    }
}
