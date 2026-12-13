// Feature: multi-platform-watch-apps, Property 12: Live_Status from the read model, round-trip and valid
//
// For any reachable Match state, the status built by LiveStatusBuilder has the Period, clock,
// Stoppage, score, Playing Time, Sideline flag, distance and HR of the watch's read model and
// DataPageModel inputs at that moment, passes the Live_Status validation rules, and
// decode(encode(s)) == s; every mutated status outside a limit is rejected (with that field's rule).
// Port of android/core/src/test/kotlin/futbol/core/live/LiveStatusPropertyTest.kt (same seeds,
// iteration count, step bound and order of Prng draws).
// **Validates: Requirements 19.7, 19.8**
import Foundation
import XCTest
@testable import FutbolCore
final class LiveStatusPropertyTests: XCTestCase {
    private let seedBase = 99_000
    private let iterations = 120
    private let steps = 150
    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure("Property 12: " + msg()) }
    }
    /// One field outside its limit and the rule that must reject it.
    private func mutate(_ rng: Prng, _ s: LiveStatus) -> (LiveStatus, String) {
        var b = s
        switch rng.intIn(0, 10) {
        case 0: b.seq = -1 - Int64(rng.intIn(0, 9)); return (b, "seq")
        case 1: b.period = rng.pick([0, 5, -1]); return (b, "period")
        case 2: b.clockMs = rng.pick([-1, LiveStatus.maxMs + 1]); return (b, "clockMs")
        case 3: b.periodLengthMs = rng.pick([59_999, 3_600_001, 0] as [Int64]); return (b, "periodLengthMs")
        case 4: b.stoppageMs = s.clockMs + 1 + Int64(rng.intIn(0, 1000)); return (b, "stoppageMs")
        case 5: b.stoppageMs = -1; return (b, "stoppageMs")
        case 6:
            if rng.bool() {
                b.home = 256
                b.away = s.away ?? 0
            } else {
                b.home = s.home ?? 0
                b.away = -1
            }
            return (b, "score")
        case 7: b.playingMs = rng.pick([-1, LiveStatus.maxMs + 1]); return (b, "playingMs")
        case 8: b.distanceM = rng.pick([-0.5, 50_000.5]); return (b, "distanceM")
        case 9: b.hr = rng.pick([19, 251, 0]); return (b, "hr")
        default:
            b.home = s.home ?? 1
            b.away = nil
            return (b, "score")
        }
    }
    func testProperty12StatusMatchesReadModel() throws {
        var built = 0
        var states = Set<MatchState.Id>()
        var nullHr = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let driver = MatchDriver(rng)
            let r = ControllerRig(scoreOn: rng.intIn(0, 3) != 0)
            _ = r.settings.setClockDown(.bool(rng.bool()))
            _ = r.settings.setHalfLength(.int(Int32(rng.intIn(1, 45))))
            _ = r.settings.setKnockout(.bool(rng.bool()))
            for step in 0..<steps {
                let st = r.ctl.getState()
                let op: MatchDriver.Op
                if st == .preMatch {
                    op = MatchDriver.Op(name: "button")
                } else if rng.intIn(0, 9) == 0 {
                    op = driver.finishOp(st)
                } else {
                    op = driver.next()
                }
                MatchDriver.run(r, op)
                let c = r.ctl
                if c.getState() == .preMatch { continue }
                let w = "seed=\(seed) step=\(step) op=\(op.name) state=\(c.getState())"
                let s = LiveStatusBuilder.build(c, r.settings, seq: Int64(step))
                built += 1
                states.insert(s.state)
                let snap = c.snapshot()
                try check(c.getState() == s.state, "\(w) state")
                try check(c.getPeriod() == s.period, "\(w) period")
                try check(c.clockMs() == s.clockMs, "\(w) clockMs")
                try check(c.clockRunning() == s.clockRunning, "\(w) clockRunning")
                try check(r.settings.clockDown() == s.countDown, "\(w) countDown")
                try check(c.periodLengthMs() == s.periodLengthMs, "\(w) periodLengthMs")
                try check(c.stoppageMs() == s.stoppageMs, "\(w) stoppageMs")
                try check((c.scoreEnabled() ? c.homeScore() : nil) == s.home, "\(w) home")
                try check((c.scoreEnabled() ? c.awayScore() : nil) == s.away, "\(w) away")
                try check(c.totalPlayingMs() == s.playingMs, "\(w) playingMs \(String(describing: c.totalPlayingMs())) \(s.playingMs)")
                try check((c.getState() != .paused) == s.onPitch, "\(w) onPitch")
                try check(snap.distanceM == s.distanceM, "\(w) distanceM \(String(describing: snap.distanceM)) \(String(describing: s.distanceM))")
                let wantHr = snap.hr.flatMap { (20...250).contains($0) ? $0 : nil }
                try check(wantHr == s.hr, "\(w) hr \(String(describing: snap.hr)) \(String(describing: s.hr))")
                if s.hr == nil { nullHr += 1 }
                let bytes = LiveStatusCodec.encode(s)
                let text = String(decoding: bytes, as: UTF8.self)
                try check(LiveStatusCodec.decode(bytes) == .ok(s), "\(w) round-trip \(text) -> \(LiveStatusCodec.decode(bytes))")
                let (bad, rule) = mutate(rng, s)
                let got = LiveStatusCodec.decode(LiveStatusCodec.encode(bad))
                try check(got == .rejected(rule), "\(w) mutated \(bad): want rejected(\(rule)) got \(got)")
            }
        }
        try check(built > iterations * 50, "built \(built)")
        let wantStates = Set(MatchState.Id.allCases.filter { $0 != .preMatch })
        try check(states.isSuperset(of: wantStates), "states \(states)")
        try check(nullHr > 0, "no null HR")
    }
}
