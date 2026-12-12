// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerShootoutPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

// Port of garmin/test/MatchControllerShootoutPropertyTest.mc.
// Property 8 (extra-time-and-penalties task 5.6; Req 5.4, 5.10, 6.1, 6.3, 6.7): Decided banner
// once per change. One iteration: random Knockout at kickoff (Knockout is always on at the End
// half of Period 2, so Penalties is offered), SHOOTOUT, then up to 60 random Kick, Undo kick and
// lock toggle steps. A reference Shootout is kept in step with every accepted Kick and undo;
// each step checks the decided alert, decidedCount(), goalTick, the knockout fact writes, the
// lock and the state. Cap iterations (every 4th seed) start with 28 home Kicks so the 30-Kick
// cap is reached. Same seeds (56000 + 0...99), draw order and splits as the Garmin test.
// Re-expressed: a Garmin "setKnockoutFields" recorder call is a fact update here
// (`updateFactsCount` delta), and `rec.etLen/penHome/penAway` read `rec.facts`. Lifecycle
// calls (`rec.calls`) must not change on any step (Garmin's single call log held both).
// **Validates: Requirements 5.4, 5.10, 6.1, 6.3, 6.7 (extra-time-and-penalties)**
final class MatchControllerShootoutPropertyTests: XCTestCase {
    private static let seedBase = 56000
    private static let ops = 60
    private static let capPrefill = 28

    private final class SoPropRun {
        let seed: Int
        let capMode: Bool
        let rng: Prng
        let ko: Bool // Knockout at kickoff
        let r = ControllerRig()
        let ref = Shootout()
        var step = 0
        var locked = false
        var base = 0 // decidedCount() at SHOOTOUT
        var changes = 0 // undecided-to-decided steps so far
        var ticks = 0 // accepted Kicks so far
        var sawDecided = false
        var sawLockedKick = false
        var sawCap = false
        var sawUndo = false

        init(_ seed: Int, _ capMode: Bool) {
            self.seed = seed
            self.capMode = capMode
            rng = Prng(seed)
            ko = (rng.next() >> 8) % 2 == 0
            r.ctl.applyHalfLength(sInt(6)) // ET Length is 1...Half Length
            r.ctl.applyEtLength(sInt(5))
            r.ctl.applyKnockout(.bool(ko))
        }

        /// High bits of the LCG: its low bits have short periods.
        func rnd(_ k: Int) -> Int { (rng.next() >> 8) % k }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure(
                "seed \(seed) step \(step) ko \(ko) locked \(locked) ref \(ref.score(true))/\(ref.kicks(true))-" +
                    "\(ref.score(false))/\(ref.kicks(false)): \(msg)"
            )
        }

        func playPeriod(_ ms: Int64) {
            r.ctl.onButton()
            r.time.advance(ms)
            r.ctl.onEndHalfConfirmed()
            r.time.advance(30000)
        }

        func toShootout() throws {
            playPeriod(60000)
            r.ctl.applyKnockout(.bool(true))
            playPeriod(60000)
            r.ctl.onPenaltiesChosen()
            if r.ctl.getState() != .shootout { throw failure("not SHOOTOUT: \(r.ctl.getState())") }
            base = r.ctl.decidedCount()
        }

        /// op: 0 Kick, 1 Undo kick, 2 lock toggle.
        func doStep(_ op: Int, _ home: Bool, _ scored: Bool) throws {
            step += 1
            let c = r.ctl
            let a = r.alr
            let calls = r.rec.calls.count
            let facts = r.rec.updateFactsCount
            let gpsCalls = r.gps.enableCalls + r.gps.disableCalls
            let eoh = a.endOfHalfCount
            let wasDecided = ref.isDecided()
            var accepted = false
            switch op {
            case 0:
                c.onKick(home, scored)
                if locked {
                    sawLockedKick = true
                } else {
                    accepted = ref.add(home, scored)
                    if accepted { ticks += 1 } else { sawCap = true }
                }
            case 1:
                let got = c.onUndoKick()
                accepted = ref.undo()
                if got != accepted { throw failure("onUndoKick \(got)") }
                sawUndo = sawUndo || accepted
            default:
                locked = !locked
                c.setLocked(locked)
                if c.isLocked() != locked { throw failure("setLocked \(locked) not accepted") }
            }
            if accepted && !wasDecided && ref.isDecided() {
                changes += 1
                sawDecided = true
            }
            if c.getState() != .shootout { throw failure("state \(c.getState())") }
            guard let sh = c.shootout() else { throw failure("no Shootout") }
            if sh.kicks(true) != ref.kicks(true) || sh.kicks(false) != ref.kicks(false) ||
                sh.score(true) != ref.score(true) || sh.score(false) != ref.score(false) {
                throw failure("Shootout \(sh.score(true))/\(sh.kicks(true))-\(sh.score(false))/\(sh.kicks(false))")
            }
            if sh.isDecided() != ref.isDecided() { throw failure("isDecided \(sh.isDecided())") }
            if a.shootoutDecidedCount != changes || c.decidedCount() != base + changes {
                throw failure("decided alerts \(a.shootoutDecidedCount) count \(c.decidedCount()) expected \(changes) / \(base + changes)")
            }
            if a.goalTickCount != ticks { throw failure("goalTick \(a.goalTickCount) expected \(ticks)") }
            if a.endOfHalfCount != eoh || r.gps.enableCalls + r.gps.disableCalls != gpsCalls {
                throw failure("endOfHalf or GPS call")
            }
            // Recorder: one knockout fact write per accepted Kick or undo when Knockout was on at
            // kickoff, nothing else; no lifecycle call on any step.
            if r.rec.calls.count != calls { throw failure("lifecycle calls \(Array(r.rec.calls[calls...])) op \(op)") }
            let want = facts + (accepted && ko ? 1 : 0)
            if r.rec.updateFactsCount != want {
                throw failure("fact updates \(r.rec.updateFactsCount - facts) op \(op) accepted \(accepted)")
            }
            if accepted && ko {
                let f = r.rec.facts
                if f?.etLen != 0 || f?.penHome != ref.score(true) || f?.penAway != ref.score(false) {
                    throw failure("knockout facts \(ks(f?.etLen)),\(ks(f?.penHome)),\(ks(f?.penAway))")
                }
            }
        }

        func run() throws {
            try toShootout()
            var randomOps = MatchControllerShootoutPropertyTests.ops
            if capMode {
                for _ in 0..<MatchControllerShootoutPropertyTests.capPrefill { try doStep(0, true, rnd(2) == 0) }
                randomOps -= MatchControllerShootoutPropertyTests.capPrefill
            }
            for _ in 0..<randomOps {
                let x = rnd(10)
                let op = x < 6 ? 0 : (x < 8 ? 1 : 2)
                // Cap iterations favour home Kicks so the 31st is tried.
                let home = capMode ? rnd(10) < 8 : rnd(2) == 0
                try doStep(op, home, rnd(2) == 0)
            }
        }
    }

    /// Runs seeds from..<to; every 4th seed is a cap iteration. Coverage: a decided change, a
    /// locked Kick, a capped Kick and an accepted undo are reached in every range.
    private func runRange(_ from: Int, _ to: Int) {
        var errors: [String] = []
        var decided = false
        var lockedKick = false
        var cap = false
        var undo = false
        for i in from..<to {
            let p = SoPropRun(Self.seedBase + i, i % 4 == 0)
            do {
                try p.run()
            } catch {
                errors.append("\(error)")
            }
            decided = decided || p.sawDecided
            lockedKick = lockedKick || p.sawLockedKick
            cap = cap || p.sawCap
            undo = undo || p.sawUndo
        }
        if !decided || !lockedKick || !cap || !undo {
            errors.append("seeds \(from)..<\(to) coverage: decided \(decided) lockedKick \(lockedKick) cap \(cap) undo \(undo)")
        }
        XCTAssertTrue(errors.isEmpty, errors.joined(separator: "\n"))
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    func testDecidedBannerA() { runRange(0, 25) }
    func testDecidedBannerB() { runRange(25, 50) }
    func testDecidedBannerC() { runRange(50, 75) }
    func testDecidedBannerD() { runRange(75, 100) }
}
