// Feature: multi-platform-watch-apps, Property 14: Live view clock
//
// For any valid status and any time since receipt Δ, LiveView.present shows the clock at
// clockMs + Δ when clockRunning and clockMs otherwise while Δ < 30 s, and "Watch not connected"
// with the clock stopped when Δ ≥ 30 s; missing values show "--".
// Port of android/core/src/test/kotlin/futbol/core/live/LiveViewClockPropertyTest.kt (same seeds,
// iteration count and order of Prng draws; one Δ in five is drawn from 0, 29 999, 30 000, 30 001).
// **Validates: Requirements 19.4, 19.5**
import Foundation
import XCTest
@testable import FutbolCore
final class LiveViewClockPropertyTests: XCTestCase {
    private let seedBase = 101_000
    private let iterations = 2000
    private func check(_ ok: Bool, _ msg: @autoclosure () -> String) throws {
        if !ok { throw PropertyFailure("Property 14: " + msg()) }
    }
    /// A valid status; the draws follow the Kotlin constructor's argument order.
    private func status(_ rng: Prng) -> LiveStatus {
        let len = Int64(rng.intIn(1, 60)) * 60_000
        let clock = Int64(rng.intIn(0, 4 * 3600)) * 1000 + Int64(rng.intIn(0, 999))
        let score = rng.bool()
        let seq = Int64(rng.intIn(0, 100_000))
        let state = rng.pick(MatchState.Id.allCases.filter { $0 != .preMatch })
        let period = rng.intIn(1, 4)
        let running = rng.bool()
        let countDown = rng.bool()
        let home: Int? = score ? rng.intIn(0, 255) : nil
        let away: Int? = score ? rng.intIn(0, 255) : nil
        let playing = Int64(rng.intIn(0, 6 * 3600)) * 1000
        let onPitch = rng.bool()
        let dist: Double? = rng.intIn(0, 3) == 0 ? nil : Double(rng.intIn(0, 50_000))
        let hr: Int? = rng.intIn(0, 3) == 0 ? nil : rng.intIn(20, 250)
        return LiveStatus(
            seq, state, period, clock, running, countDown, len, max(0, clock - len), home, away,
            playing, onPitch, dist, hr
        )
    }
    func testProperty14ClockAndConnection() throws {
        var lost = 0
        for i in 0..<iterations {
            let seed = seedBase + i
            let rng = Prng(seed)
            let s = status(rng)
            if case .ok = LiveStatusCodec.decode(LiveStatusCodec.encode(s)) {} else {
                throw PropertyFailure("Property 14: seed=\(seed) step=valid \(s) -> \(LiveStatusCodec.decode(LiveStatusCodec.encode(s)))")
            }
            let d: Int64
            if rng.intIn(0, 4) == 0 {
                d = rng.pick([0, 29_999, 30_000, 30_001] as [Int64])
            } else {
                d = Int64(rng.intIn(0, 120_000))
            }
            let v = LiveView.present(s, d)
            let w = "seed=\(seed) step=present delta=\(d) status=\(s)"
            let connected = d < 30_000
            try check(connected == v.connected, "\(w) connected=\(v.connected)")
            try check((connected ? nil : "Watch not connected") == v.notConnectedText, "\(w) notConnectedText=\(String(describing: v.notConnectedText))")
            let want = !s.clockRunning ? s.clockMs : s.clockMs + min(d, 30_000)
            try check(want == v.shownClockMs, "\(w) shownClockMs=\(String(describing: v.shownClockMs)) want \(want)")
            let wantText = Format.mmss(Format.displayClockMs(want, s.periodLengthMs, s.countDown))
            try check(wantText == v.clockText, "\(w) clockText=\(v.clockText) want \(wantText)")
            if !connected {
                lost += 1
                // Stopped: any later Δ shows the same clock.
                let later = LiveView.present(s, d + Int64(rng.intIn(0, 60_000))).shownClockMs
                try check(v.shownClockMs == later, "\(w) later shownClockMs=\(String(describing: later))")
            }
            try check((s.distanceM == nil) == (v.distanceText == "--"), "\(w) distanceText=\(v.distanceText)")
            try check((s.hr == nil) == (v.hrText == "--"), "\(w) hrText=\(v.hrText)")
            if s.home == nil {
                try check(v.homeScoreText == nil && v.awayScoreText == nil, "\(w) score texts not nil")
            } else {
                try check(s.home.map { String($0) } == v.homeScoreText, "\(w) homeScoreText=\(String(describing: v.homeScoreText))")
                try check(s.away.map { String($0) } == v.awayScoreText, "\(w) awayScoreText=\(String(describing: v.awayScoreText))")
            }
        }
        try check(lost > iterations / 10, "lost \(lost)")
        let none = LiveView.present(nil, 0)
        try check(none.clockText == "--", "no status clockText=\(none.clockText)")
        try check(none.hrText == "--", "no status hrText=\(none.hrText)")
        try check(none.shownClockMs == nil, "no status shownClockMs")
    }
}
