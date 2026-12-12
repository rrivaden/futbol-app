// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerBreakInvariantPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerBreakInvariantPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 10: Nothing is recorded outside a Period
//
// A Knockout Match driven by its observed state. In every Break (HALFTIME of any kind,
// FULL_TIME, SHOOTOUT) random allowed or ignored intents run. After each step: Session timer
// running, GPS off, Match Clock and score unchanged, per-Period stats unchanged, no end-of-half
// alert. Re-expressed: the Garmin "only new recorder calls are setSessionFields /
// setKnockoutFields" becomes "no new lifecycle call, and the period and Playing/Sideline time
// facts unchanged" (session and knockout facts may change with the settings).
// **Validates: Requirements 1.8, 2.2, 5.9 (extra-time-and-penalties)**
//
// The three Garmin watchdog splits (seeds 0...33, 34...66, 67...99) are three ranges here too,
// so each range keeps its coverage check and its forced Extra time seed.
final class MatchControllerBreakInvariantPropertyTests: XCTestCase {
    private static let seedBase = 58000
    private static let maxPeriods = 12

    private final class BiRun {
        let seed: Int
        let forceEt: Bool
        let rng: Prng
        let r = ControllerRig()
        var ctl: MatchController { r.ctl }
        var step = 0
        var sawHt = false
        var sawEtBreak = false
        var sawEtHt = false
        var sawFtReg = false
        var sawFtEt = false
        var sawShootout = false
        var nCalls = 0
        var clock: Int64 = 0
        var home: Int?
        var away: Int?
        var nStats = 0
        var lastPlaying: Int64 = 0
        var alerts = 0
        var alertsCtl = 0
        var savedTimeFacts: [Int]?

        init(_ seed: Int, _ forceEt: Bool) {
            self.seed = seed
            self.forceEt = forceEt
            rng = Prng(seed)
            ctl.applyScoreEnabled(.bool(rng.next() % 4 != 0))
            ctl.applyKnockout(.bool(true))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("seed \(seed) step \(step) state \(ctl.getState()) period \(ctl.getPeriod()): \(msg)")
        }

        private func timeFacts() -> [Int]? {
            r.rec.facts.map { [$0.period, $0.lapPlayingSec, $0.lapSidelineSec, $0.totalPlayingSec, $0.totalSidelineSec] }
        }

        func snap() {
            nCalls = r.rec.calls.count
            clock = ctl.clockMs()
            home = ctl.homeScore()
            away = ctl.awayScore()
            let ps = ctl.periodStats()
            nStats = ps.count
            lastPlaying = nStats > 0 ? ps[nStats - 1].playingMs : 0
            alerts = r.alr.endOfHalfCount
            alertsCtl = ctl.alertCount()
            savedTimeFacts = timeFacts()
        }

        func check(_ what: String) throws {
            if !r.rec.started { throw failure("\(what): Session timer stopped") }
            if r.gps.enabled { throw failure("\(what): GPS on") }
            if ctl.clockMs() != clock { throw failure("\(what): clock \(clock) -> \(ctl.clockMs())") }
            if ctl.homeScore() != home || ctl.awayScore() != away { throw failure("\(what): score changed") }
            if r.rec.calls.count != nCalls { throw failure("\(what): recorder calls \(Array(r.rec.calls[nCalls...]))") }
            if timeFacts() != savedTimeFacts {
                throw failure("\(what): time facts \(String(describing: savedTimeFacts)) -> \(String(describing: timeFacts()))")
            }
            let ps = ctl.periodStats()
            if ps.count != nStats { throw failure("\(what): periodStats size \(nStats) -> \(ps.count)") }
            if nStats > 0 && ps[nStats - 1].playingMs != lastPlaying { throw failure("\(what): last playingMs changed") }
            if r.alr.endOfHalfCount != alerts || ctl.alertCount() != alertsCtl { throw failure("\(what): end-of-half alert") }
        }

        func breakIntent() -> String {
            switch rng.next() % 12 {
            case 0, 1:
                r.time.advance(Int64(1000 * (rng.next() % 900)))
                ctl.tick()
                return "tick"
            case 2:
                ctl.applyHalfLength(.int(Int32(1 + rng.next() % 60)))
                return "halfLength"
            case 3:
                ctl.applyEtLength(.int(Int32(1 + rng.next() % 30)))
                return "etLength"
            case 4:
                ctl.applyPosition(.int(Int32(rng.next() % 5)))
                return "position"
            case 5:
                ctl.applyNumPeriods(.int(Int32(1 + rng.next() % 4)))
                return "numPeriods"
            case 6:
                ctl.applyKnockout(.bool(rng.next() % 2 == 0))
                ctl.applyScoreEnabled(.bool(rng.next() % 2 == 0))
                ctl.applyClockDown(.bool(rng.next() % 2 == 0))
                return "toggles"
            case 7:
                ctl.setLocked(!ctl.isLocked())
                return "lock"
            case 8:
                ctl.onKick(rng.next() % 2 == 0, rng.next() % 2 == 0)
                return "kick"
            case 9:
                ctl.onUndoKick()
                return "undoKick"
            case 10:
                ctl.onGoal(rng.next() % 2 == 0)
                return "goal"
            default:
                if rng.next() % 2 == 0 {
                    ctl.onUndoGoal()
                    return "undoGoal"
                }
                if ctl.getState() != .fullTime { ctl.onExtraTimeChosen() } // ignored outside FULL_TIME
                return "extraTime"
            }
        }

        func breakSteps() throws {
            let st = ctl.getState()
            let steps = 3 + rng.next() % 8
            for _ in 0..<steps {
                step += 1
                snap()
                let what = breakIntent()
                if ctl.getState() != st { throw failure("\(what): state changed to \(ctl.getState())") }
                try check(what)
            }
            ctl.setLocked(false)
        }

        func playSteps() {
            let steps = rng.next() % 5
            for _ in 0..<steps {
                step += 1
                let a = rng.next() % 4
                if a <= 1 {
                    r.time.advance(Int64(1000 * (rng.next() % 600)))
                    ctl.tick()
                } else if a == 2 {
                    ctl.onButton()
                } else {
                    ctl.onGoal(rng.next() % 2 == 0)
                }
            }
        }

        func run() throws {
            for _ in 0..<(MatchControllerBreakInvariantPropertyTests.maxPeriods * 2) {
                step += 1
                var st = ctl.getState()
                if st == .preMatch || st == .halftime {
                    ctl.onButton()
                    if ctl.getState() != .playing { throw failure("kickoff") }
                    playSteps()
                    ctl.applyKnockout(.bool(true))
                    ctl.onEndHalfConfirmed()
                    st = ctl.getState()
                    if st == .halftime {
                        let bk = ctl.breakKind()
                        sawHt = sawHt || bk == .breakHalfTime
                        sawEtBreak = sawEtBreak || bk == .breakEt
                        sawEtHt = sawEtHt || bk == .breakEtHalfTime
                    } else if st != .fullTime {
                        throw failure("End half with Knockout on")
                    }
                    try breakSteps()
                } else if st == .fullTime {
                    let et = ctl.offersExtraTime()
                    sawFtReg = sawFtReg || et
                    sawFtEt = sawFtEt || !et
                    snap()
                    if et && (forceEt || rng.next() % 4 != 0) {
                        ctl.onExtraTimeChosen()
                        if ctl.getState() != .halftime || ctl.breakKind() != .breakEt {
                            throw failure("Extra time not accepted")
                        }
                        sawEtBreak = true
                        try check("extraTimeChosen")
                        try breakSteps()
                    } else {
                        ctl.onPenaltiesChosen()
                        if ctl.getState() != .shootout { throw failure("Penalties not accepted") }
                        sawShootout = true
                        try check("penaltiesChosen")
                        try breakSteps()
                        ctl.onEndShootoutConfirmed()
                        if ctl.getState() != .summary { throw failure("End shootout") }
                        return
                    }
                } else {
                    throw failure("unexpected state")
                }
            }
            throw failure("loop ended without Summary")
        }
    }

    private func runRange(_ from: Int, _ to: Int) throws {
        var cov = [Bool](repeating: false, count: 6)
        for i in from..<to {
            let r = BiRun(Self.seedBase + i, i == from)
            try r.run()
            cov[0] = cov[0] || r.sawHt
            cov[1] = cov[1] || r.sawEtBreak
            cov[2] = cov[2] || r.sawEtHt
            cov[3] = cov[3] || r.sawFtReg
            cov[4] = cov[4] || r.sawFtEt
            cov[5] = cov[5] || r.sawShootout
        }
        XCTAssertTrue(cov.allSatisfy { $0 }, "seeds \(from)..<\(to) coverage gap \(cov)")
    }

    func testBreakInvariant() throws {
        try runRange(0, 34)
        try runRange(34, 67)
        try runRange(67, 100)
    }
}
