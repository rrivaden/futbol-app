// Feature: multi-platform-watch-apps, Property 13: Live scheduling
//
// For any timeline of ticks, intents and lease open/close messages, LiveScheduler sends only while
// a Match is in progress and the lease is valid, sends at every immediate event (score, Sideline
// flag, Period start or end, Kick, Summary entry) and whenever 10 s passed since the last send,
// and never otherwise. The oracle below is written from design "Live match view" (Scheduling),
// reading the controller directly.
// Port of android/core/src/test/kotlin/futbol/core/live/LiveSchedulerPropertyTest.kt (same seeds,
// iteration count, step bound and order of Prng draws).
// **Validates: Requirements 19.1, 19.2**
import Foundation
import XCTest
@testable import FutbolCore
final class LiveSchedulerPropertyTests: XCTestCase {
    private let seedBase = 100_000
    private let iterations = 150
    private let steps = 250
    /// Independent model of the scheduling rules.
    private final class Oracle {
        struct Facts: Equatable {
            let home: Int?
            let away: Int?
            let paused: Bool
            let period: Int
            let open: Bool
            let kicks: Int
        }
        var openAt: Int64?
        var closed = false
        var sentThisLease = false
        var lastSendAt: Int64 = 0
        var last: (Facts, MatchState.Id)?
        var seq: Int64 = 0
        var reasons: [String: Int] = [:]
        func valid(_ now: Int64) -> Bool {
            guard let t = openAt else { return false }
            return !closed && now - t < 30_000
        }
        func lease(_ open: Bool, _ now: Int64) {
            if open {
                if !valid(now) { sentThisLease = false }
                openAt = now
                closed = false
            } else {
                closed = true
            }
        }
        private func facts(_ c: MatchController) -> Facts {
            let st = c.getState()
            return Facts(
                home: c.homeScore(), away: c.awayScore(), paused: st == .paused, period: c.getPeriod(),
                open: st == .playing || st == .paused, kicks: c.shootoutKicks().count
            )
        }
        func poll(_ c: MatchController, _ now: Int64) -> Int64? {
            let st = c.getState()
            if st == .preMatch || !valid(now) { return nil }
            let f = facts(c)
            let reason: String
            if !sentThisLease || last == nil {
                reason = "lease"
            } else if last!.0 != f {
                reason = "event"
            } else if st == .summary && last!.1 != .summary {
                reason = "summary"
            } else if now - lastSendAt >= 10_000 {
                reason = "cadence"
            } else {
                return nil
            }
            reasons[reason, default: 0] += 1
            sentThisLease = true
            lastSendAt = now
            last = (f, st)
            seq += 1
            return seq
        }
    }
    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure("Property 13: " + msg()) }
    }
    func testProperty13SchedulerMatchesOracle() throws {
        var total: [String: Int] = [:]
        var refused = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let driver = MatchDriver(rng)
            let r = ControllerRig(scoreOn: rng.intIn(0, 4) != 0)
            _ = r.settings.setHalfLength(.int(Int32(rng.intIn(1, 5))))
            _ = r.settings.setKnockout(.bool(rng.bool()))
            let sched = LiveScheduler()
            let oracle = Oracle()
            for step in 0..<steps {
                let st = r.ctl.getState()
                let op: MatchDriver.Op
                if st == .preMatch {
                    op = rng.intIn(0, 2) == 0
                        ? MatchDriver.Op(name: "button")
                        : MatchDriver.Op(name: "tick", ms: Int64(rng.intIn(1, 15)) * 1000)
                } else if rng.intIn(0, 7) == 0 {
                    op = driver.finishOp(st)
                } else {
                    op = driver.next()
                }
                MatchDriver.run(r, op)
                let now = r.time.nowMs()
                switch rng.intIn(0, 9) {
                case 0, 1, 2:
                    sched.onLease(true, now)
                    oracle.lease(true, now)
                case 3:
                    if rng.intIn(0, 3) == 0 {
                        sched.onLease(false, now)
                        oracle.lease(false, now)
                    }
                default: break
                }
                let want = oracle.poll(r.ctl, now)
                let got = sched.poll(LiveScheduler.Snapshot.of(r.ctl), now)
                try check(
                    want == got,
                    "seed=\(seed) step=\(step) op=\(op.name) t=\(now) state=\(r.ctl.getState()) want=\(String(describing: want)) got=\(String(describing: got))"
                )
                if want == nil && r.ctl.getState() != .preMatch { refused += 1 }
            }
            for (k, v) in oracle.reasons { total[k, default: 0] += v }
        }
        for k in ["lease", "event", "summary", "cadence"] {
            try check((total[k] ?? 0) > 10, "coverage \(k): \(total)")
        }
        try check(refused > 100, "refused \(refused)")
    }
}
