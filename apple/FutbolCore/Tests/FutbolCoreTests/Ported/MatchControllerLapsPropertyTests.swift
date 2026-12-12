// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerLapsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerLapsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
//
// One iteration drives a Match with Knockout on or off towards a target end path (seed index
// mod 6): Save after FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT or STOPPED, or app exit in
// FULL_TIME or SHOOTOUT, with or without Extra time and 0...2 Resume round trips. At Save / exit
// the facts at lap close are k = Last Played Period entries, periods 1...k, each with the
// stoppage of that Period against its own length; addLap was called k - 1 times; the last
// numPeriods fact is 2. In Summary and SAVE_MENU periodStats() has k records whose playingMs
// sum to totalPlayingMs() and to the time spent in PLAYING; the Session timer is at least that.
// The Shootout adds no lap; Number of Periods changes are rejected after Extra time and in
// FULL_TIME / SHOOTOUT.
// Re-expressed: `closedLaps` [period, stoppageSec] is `factsAtLapClose`; `rec.numPeriods`,
// `rec.etLen`, `rec.penHome`, `rec.penAway` are the fields of `rec.facts`.
// **Validates: Requirements 2.2, 7.1, 7.2, 8.1, 8.8, 8.11, 11.8 (extra-time-and-penalties)**
final class MatchControllerLapsPropertyTests: XCTestCase {
    private static let seedBase = 59000
    private static let maxSteps = 80
    private static let n = 2

    private struct Lap: Equatable, CustomStringConvertible {
        let period: Int?
        let stoppageSec: Int?
        var description: String { "[\(ks(period)), \(ks(stoppageSec))]" }
    }

    private static func laps(_ rec: FakeRecorder) -> [Lap] {
        rec.factsAtLapClose.map { Lap(period: $0?.period, stoppageSec: $0?.stoppageSec) }
    }

    private final class LpRun {
        let seed: Int
        let target: Int
        let rng: Prng
        let r = ControllerRig()
        var ctl: MatchController { r.ctl }
        var rec: FakeRecorder { r.rec }
        var step = 0
        let halfLen: Int
        let etLen: Int
        let wantResumes: Int
        var ko: Bool
        var resumes = 0
        var expStop = [Int](repeating: 0, count: 6)
        var endedVia = -1
        var sawEt = false
        var playMs: Int64 = 0

        init(_ seed: Int, _ target: Int) {
            self.seed = seed
            self.target = target
            rng = Prng(seed)
            halfLen = rng.intIn(1, 45)
            etLen = rng.intIn(1, halfLen)
            wantResumes = rng.next() % 3
            ko = false
            ctl.applyHalfLength(sInt(halfLen))
            ctl.applyEtLength(sInt(etLen))
            ctl.applyScoreEnabled(.bool(rng.bool()))
            ko = target == 2 || target == 4 || target == 5 || rng.bool()
            ctl.applyKnockout(.bool(ko))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("seed \(seed) target \(target) step \(step) state \(ctl.getState()) period \(ctl.getPeriod()): \(msg)")
        }

        func stopSec(_ p: Int, _ c: Int64) -> Int {
            let len = p > MatchControllerLapsPropertyTests.n ? etLen : halfLen
            let d = c - Int64(len) * 60000
            return MatchFacts.secU16(d > 0 ? d : 0)
        }

        func checkStats(_ what: String) throws {
            let ps = ctl.periodStats()
            let k = ctl.getPeriod()
            if ps.count != k { throw failure("\(what): periodStats size \(ps.count) != \(k)") }
            var sum: Int64 = 0
            for i in ps.indices {
                if ps[i].period != i + 1 { throw failure("\(what): record \(i) period \(ps[i].period)") }
                sum += ps[i].playingMs
            }
            let tot = ctl.totalPlayingMs()
            if tot == nil || tot != sum { throw failure("\(what): totalPlayingMs \(ks(tot)) != sum \(sum)") }
            if sum != playMs { throw failure("\(what): sum \(sum) != time in PLAYING \(playMs)") }
            if rec.timerMs() < sum { throw failure("\(what): timer \(rec.timerMs()) < sum \(sum)") }
        }

        func checkNumFrozen(_ what: String) throws {
            if ctl.applyNumPeriods(sInt(rng.intIn(1, 4))) { throw failure("\(what): Number of Periods change accepted") }
        }

        func playSteps() throws {
            let steps = rng.next() % 5
            for _ in 0..<steps {
                step += 1
                let a = rng.next() % 6
                if a <= 2 {
                    let dt = Int64(1000 * (rng.next() % 900))
                    if ctl.getState() == .playing { playMs += dt }
                    r.time.advance(dt)
                    ctl.tick()
                } else if a == 3 {
                    ctl.onButton()
                } else if a == 4 {
                    ctl.onGoal(rng.bool())
                } else if target == 0 || target == 1 || target == 3 {
                    ko = !ko
                    ctl.applyKnockout(.bool(ko))
                }
                if ctl.etPlayed() { try checkNumFrozen("play") }
            }
        }

        func breakTicks() {
            let steps = rng.next() % 3
            for _ in 0..<steps {
                step += 1
                r.time.advance(Int64(1000 * (rng.next() % 900)))
                ctl.tick()
            }
        }

        func finish(_ save: Bool, _ via: Int) throws {
            let k = ctl.getPeriod()
            if k < 1 || k > MatchControllerLapsPropertyTests.n + 2 { throw failure("bad period at finish") }
            expStop[k - 1] = stopSec(k, ctl.clockMs())
            let addLaps = rec.count("addLap")
            if save {
                if !ctl.onSaveChosen() { throw failure("save failed") }
            } else {
                ctl.onAppExit()
            }
            endedVia = via
            if !rec.saved || ctl.getState() != .preMatch { throw failure("not saved") }
            if rec.count("addLap") != addLaps || addLaps != k - 1 { throw failure("addLap count \(rec.count("addLap")) for k \(k)") }
            let l = MatchControllerLapsPropertyTests.laps(rec)
            if l.count != k { throw failure("laps \(l.count) != k \(k)") }
            for i in 0..<k where l[i] != Lap(period: i + 1, stoppageSec: expStop[i]) {
                throw failure("lap \(i) = \(l[i]), want [\(i + 1), \(expStop[i])]")
            }
            if rec.facts?.numPeriods != MatchControllerLapsPropertyTests.n { throw failure("num_periods \(ks(rec.facts?.numPeriods))") }
        }

        func inPeriod() throws {
            try playSteps()
            step += 1
            if target == 3 && rng.bool() {
                if ctl.getState() == .playing { ctl.onButton() }
                ctl.onStopTapped()
                if ctl.getState() != .summary { throw failure("Stop") }
                return
            }
            let p = ctl.getPeriod()
            ctl.onEndHalfConfirmed()
            let st = ctl.getState()
            if st != .halftime && st != .fullTime && st != .summary { throw failure("End half") }
            if ctl.getPeriod() != p || ctl.periodStats().count != p { throw failure("End half changed period or stats") }
            expStop[p - 1] = stopSec(p, ctl.clockMs())
        }

        func fullTime() throws {
            try checkNumFrozen("fullTime")
            let et = ctl.offersExtraTime()
            if target == 4 && (!et || rng.bool()) { return try finish(false, 4) }
            if et && rng.bool() {
                ctl.onExtraTimeChosen()
                sawEt = true
                if ctl.getState() != .halftime { throw failure("Extra time") }
                return
            }
            if target == 2 || target == 5 || (target != 0 && rng.bool()) {
                ctl.onPenaltiesChosen()
                if ctl.getState() != .shootout { throw failure("Penalties") }
                return
            }
            ctl.onEndMatchConfirmed()
            if ctl.getState() != .summary { throw failure("End match") }
        }

        func shootout() throws {
            let addLaps = rec.count("addLap")
            let nLaps = rec.factsAtLapClose.count
            let kicks = rng.next() % 12
            for _ in 0..<kicks {
                step += 1
                if rng.next() % 5 == 0 { ctl.onUndoKick() } else { ctl.onKick(rng.bool(), rng.bool()) }
            }
            try checkNumFrozen("shootout")
            if rec.count("addLap") != addLaps || rec.factsAtLapClose.count != nLaps { throw failure("Shootout added a lap") }
            if target == 5 { return try finish(false, 5) }
            ctl.onEndShootoutConfirmed()
            if ctl.getState() != .summary { throw failure("End shootout") }
        }

        func summary() throws {
            try checkStats("summary")
            ctl.onSummaryDone()
            if ctl.getState() != .saveMenu { throw failure("SAVE_MENU") }
            try checkStats("saveMenu")
            if resumes < wantResumes {
                resumes += 1
                ctl.onResumeChosen()
                return
            }
            let via: Int
            switch ctl.endReason() {
            case .finished: via = 0
            case .endedAtHalftime: via = 1
            case .endedAtShootout: via = 2
            default: via = 3
            }
            try finish(true, via)
        }

        func run() throws {
            for _ in 0..<MatchControllerLapsPropertyTests.maxSteps {
                step += 1
                if let np = rec.facts?.numPeriods, np != MatchControllerLapsPropertyTests.n { throw failure("num_periods \(np)") }
                let st = ctl.getState()
                switch st {
                case .preMatch, .halftime:
                    if st == .preMatch && endedVia >= 0 { return }
                    if st == .halftime {
                        if ctl.etPlayed() { try checkNumFrozen("halftime") }
                        breakTicks()
                        if target == 1 && rng.bool() {
                            ctl.onEndMatchConfirmed()
                            continue
                        }
                    }
                    let nl = rec.factsAtLapClose.count
                    let p = ctl.getPeriod()
                    ctl.onButton()
                    if ctl.getState() != .playing || ctl.getPeriod() != p + 1 ||
                        rec.factsAtLapClose.count != (p == 0 ? 0 : nl + 1) {
                        throw failure("kickoff")
                    }
                    try inPeriod()
                case .playing, .paused: try inPeriod()
                case .fullTime: try fullTime()
                case .shootout: try shootout()
                case .summary: try summary()
                default: throw failure("unexpected state")
                }
            }
            throw failure("loop ended without Save or exit")
        }
    }

    private func runRange(_ from: Int, _ to: Int) throws {
        var cov = [Bool](repeating: false, count: 8)
        var runs = 0
        for i in from..<to {
            let r = LpRun(Self.seedBase + i, i % 6)
            try r.run()
            runs += 1
            if r.endedVia >= 0 { cov[r.endedVia] = true }
            cov[6] = cov[6] || r.sawEt
            cov[7] = cov[7] || r.resumes > 0
        }
        XCTAssertEqual(to - from, runs)
        for j in cov.indices { XCTAssertTrue(cov[j], "seeds \(from)..<\(to) coverage gap \(j)") }
    }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    func testLapsA() throws { try runRange(0, 50) }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    func testLapsB() throws { try runRange(50, 100) }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    // Example: 2 x 45 + 2 x 15 with a 30-Kick Shootout (15 home, 15 away) -> 4 laps [1, 2, 3, 4],
    // ET stoppage against 15 minutes, num_periods 2.
    func testLapsExample() {
        let r = ControllerRig()
        let ctl = r.ctl
        let rec = r.rec
        ctl.applyHalfLength(sInt(45))
        ctl.applyEtLength(sInt(15))
        ctl.applyKnockout(.bool(true))
        let ends: [Int64] = [47 * 60000, 48 * 60000, 16 * 60000, 17 * 60000 + 30000]
        for p in 0..<4 {
            ctl.onButton()
            r.time.advance(ends[p])
            ctl.tick()
            ctl.onEndHalfConfirmed()
            if p == 1 {
                XCTAssertEqual(Id.fullTime, ctl.getState(), "no FULL_TIME after 2nd half")
                ctl.onExtraTimeChosen()
            }
            if p < 3 {
                r.time.advance(5 * 60000)
                ctl.tick()
            }
        }
        XCTAssertEqual(Id.fullTime, ctl.getState(), "no FULL_TIME after 2nd ET half")
        ctl.onPenaltiesChosen()
        for i in 0..<15 {
            ctl.onKick(true, i % 3 != 0)
            ctl.onKick(false, i % 2 == 0)
        }
        let sh = ctl.shootout()
        XCTAssertTrue(sh != nil && sh?.kicks(true) == 15 && sh?.kicks(false) == 15, "Shootout kicks")
        XCTAssertEqual(3, rec.count("addLap"), "addLap before save")
        ctl.onEndShootoutConfirmed()
        XCTAssertEqual(4, ctl.periodStats().count)
        ctl.onSummaryDone()
        XCTAssertEqual(4, ctl.periodStats().count)
        XCTAssertTrue(ctl.onSaveChosen(), "save")
        XCTAssertEqual(
            [Lap(period: 1, stoppageSec: 120), Lap(period: 2, stoppageSec: 180), Lap(period: 3, stoppageSec: 60), Lap(period: 4, stoppageSec: 150)],
            Self.laps(rec)
        )
        let f = rec.facts
        XCTAssertTrue(
            f != nil && f?.numPeriods == 2 && f?.etLen == 15 && f?.penHome == 10 && f?.penAway == 8,
            "fields \(String(describing: f))"
        )
    }
}
