// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/ShootoutPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

// Port of garmin/test/ShootoutPropertyTest.mc (the ten Property 6 watchdog splits are merged).
//
// Feature: extra-time-and-penalties, Property 5: Kick then undo restores the Shootout
// For any Kick sequence (random team and result, length 0...70 so caps are reached) and any
// further Kick that is accepted, undo() restores kicks, score and kickAt for both teams.
// undo() on an empty Shootout returns false and changes nothing.
// Validates: Requirements 5.5, 5.6, 5.12
//
// Feature: extra-time-and-penalties, Property 6: Shootout invariants
// For any Kick sequence in any team order with random undo() calls mixed in, after every step
// the counters equal the counts over a reference list, kickAt matches the reference for every
// index, score <= kicks <= 30 per team, size() == kicks(true) + kicks(false), add returns
// false exactly when the team already had 30 Kicks, and undo returns false exactly when the
// reference list is empty.
// Validates: Requirements 5.5, 5.6, 5.7, 5.8, 5.12, 5.13
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
final class ShootoutPropertyTests: XCTestCase {
    private static let iterations = 100
    private static let maxSeq = 70
    private static let seedP5 = 5000
    private static let seedP6 = 6000

    /// Per-team snapshot: [kicks, score, kickAt 0...kicks].
    private func snapshot(_ s: Shootout, _ home: Bool) -> [Int] {
        let k = s.kicks(home)
        var out = [k, s.score(home)]
        for i in 0...k { out.append(s.kickAt(home, i) ? 1 : 0) }
        return out
    }

    private func runP5Seed(_ seed: Int) {
        let rng = Prng(seed)
        let s = Shootout()
        let pHome = rng.intIn(10, 90)
        let n = rng.intIn(0, Self.maxSeq)
        for _ in 0..<n { s.add(rng.intIn(0, 99) < pHome, rng.bool()) }
        let beforeH = snapshot(s, true)
        let beforeA = snapshot(s, false)
        let beforeSize = s.size()
        let home = rng.bool()
        let full = s.kicks(home) >= Shootout.maxKicks
        let ok = s.add(home, rng.bool())
        if ok == full {
            XCTFail("Property 5 failed: seed=\(seed) step=\(n) op=add returned \(ok) at cap \(full)")
            return
        }
        if ok && !s.undo() {
            XCTFail("Property 5 failed: seed=\(seed) step=\(n) op=undo returned false after an accepted Kick")
            return
        }
        if beforeH != snapshot(s, true) || beforeA != snapshot(s, false) || s.size() != beforeSize {
            XCTFail("Property 5 failed: seed=\(seed) step=\(n) op=undo state not restored (size \(s.size()) != \(beforeSize))")
        }
    }

    private func check(_ s: Shootout, _ refH: [Bool], _ refA: [Bool]) -> String? {
        for t in 0..<2 {
            let home = t == 0
            let ref = home ? refH : refA
            let scored = ref.filter { $0 }.count
            let k = s.kicks(home)
            let sc = s.score(home)
            if k != ref.count || sc != scored { return "team \(t): kicks/score \(k)/\(sc) != \(ref.count)/\(scored)" }
            if sc > k || k > Shootout.maxKicks { return "team \(t): score \(sc) kicks \(k) out of bounds" }
            for i in ref.indices where s.kickAt(home, i) != ref[i] {
                return "team \(t): kickAt(\(i)) != \(ref[i])"
            }
            if s.kickAt(home, ref.count) { return "team \(t): kickAt past end is true" }
        }
        if s.size() != s.kicks(true) + s.kicks(false) {
            return "size \(s.size()) != \(s.kicks(true)) + \(s.kicks(false))"
        }
        return nil
    }

    /// False after the first failure, so a failing seed reports once.
    private func runP6Seed(_ seed: Int) -> Bool {
        let rng = Prng(seed)
        let s = Shootout()
        var refH: [Bool] = []
        var refA: [Bool] = []
        var order: [Bool] = [] // team of each accepted Kick, in Kick order
        let pHome = rng.intIn(10, 90)
        let pUndo = rng.intIn(0, 15)
        let n = rng.intIn(0, Self.maxSeq)
        for step in 0..<n {
            let op: String
            if rng.intIn(0, 99) < pUndo {
                op = "undo"
                let undone = s.undo()
                let expected = !order.isEmpty
                if undone != expected {
                    XCTFail("Property 6 failed: seed=\(seed) step=\(step) op=undo returned \(undone)")
                    return false
                }
                if expected {
                    if order.removeLast() { refH.removeLast() } else { refA.removeLast() }
                }
            } else {
                let home = rng.intIn(0, 99) < pHome
                let scored = rng.bool()
                op = "add(\(home),\(scored))"
                let ok = s.add(home, scored)
                let full = (home ? refH : refA).count >= Shootout.maxKicks
                if ok == full {
                    XCTFail("Property 6 failed: seed=\(seed) step=\(step) op=\(op) returned \(ok) at cap \(full)")
                    return false
                }
                if ok {
                    if home { refH.append(scored) } else { refA.append(scored) }
                    order.append(home)
                }
            }
            if let msg = check(s, refH, refA) {
                XCTFail("Property 6 failed: seed=\(seed) step=\(step) op=\(op): \(msg)")
                return false
            }
        }
        return true
    }

    func testShootoutUndoRestores() {
        for it in 0..<Self.iterations { runP5Seed(Self.seedP5 + it) }
    }

    func testShootoutInvariants() {
        for it in 0..<Self.iterations where !runP6Seed(Self.seedP6 + it) { return }
    }

    /// undo() on an empty Shootout returns false and changes nothing; the 31st Kick for a team
    /// is ignored and the other team can still kick.
    func testShootoutExamples() {
        let s = Shootout()
        XCTAssertFalse(s.undo())
        XCTAssertEqual(0, s.size())
        XCTAssertEqual(0, s.kicks(true))
        XCTAssertEqual(0, s.kicks(false))
        for i in 0..<Shootout.maxKicks { XCTAssertTrue(s.add(true, true), "home Kick \(i + 1)") }
        XCTAssertFalse(s.add(true, false))
        XCTAssertEqual(30, s.kicks(true))
        XCTAssertEqual(30, s.score(true))
        XCTAssertEqual(30, s.size())
        XCTAssertTrue(s.add(false, false))
        XCTAssertEqual(1, s.kicks(false))
        XCTAssertEqual(31, s.size())
    }
}
