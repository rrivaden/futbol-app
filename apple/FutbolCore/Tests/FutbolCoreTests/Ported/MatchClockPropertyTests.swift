// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchClockPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/MatchClockPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 5: Stoppage Time formula
// For any clock value c >= 0 and Half Length L in [1,60], stoppageMs(L) = max(0, c - L*60000),
// and the stoppage counter is displayed iff the result is > 0.
// Validates: Requirements 2.4, 4.3
//
// Each iteration drives a MatchClock (on a FakeTime) through a random sequence of start /
// stop / advance / reset steps and checks $0 against a reference model after every step.
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
final class MatchClockPropertyTests: XCTestCase {


    // Small, up to 10 min, or landing the model clock on / next to the Half Length boundary.
    private func genAdvance(_ rng: Prng, _ model: Int64, _ halfLenMs: Int64, _ running: Bool) -> Int64 {
        var kind = rng.intIn(0, 3)
        return { () in if (kind == 0) {
            return rng.intIn(0, 5000).toLong()
        } else if (kind == 1) {
            return rng.intIn(0, 10 * 60000).toLong()
        } else if (running && model < halfLenMs + 1) {
            var target = halfLenMs + rng.intIn(-1, 1)
                return ((target > model) ? target - model : Int64(0))
        } else {
            return rng.intIn(0, 90000).toLong()
        } }()
    }

    private func check(_ clock: MatchClock, _ model: Int64, _ len: Int) -> String? {
        var expected = maxOf(Int64(0), model - len * MIN_MS)
        var s = clock.stoppageMs(len)
        if s != expected { return "L \(ks(len)) c \(ks(model)): stoppageMs \(ks(s)) != \(ks(expected))" }
        var shown = s > 0
        if shown != (model > len * MIN_MS) { return "L \(ks(len)) c \(ks(model)): shown \(ks(shown)) but past half \(ks(model > len * MIN_MS))" }
        if shown && Format.plusMmss(s) != "+" + Format.mmss(s) { return "L \(ks(len)) c \(ks(model)): text \(ks(Format.plusMmss(s)))" }
        return nil
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        var time = FakeTime(rng.intIn(0, 1000000).toLong())
        var clock = MatchClock(time)
        var len = rng.intIn(1, 60)
        var halfLenMs = len * MIN_MS
        var model = Int64(0)
        var running = false
        check(clock, model, len).let_ { fail("Property 5 failed: seed=\(ks(seed)) step=0 op=initial: \(ks($0))") }
        for step in 1...STEPS {
            var r = rng.intIn(0, 19)
            var op: String
            if (r < 4) {
                op = "start"
                clock.start()
                running = true
            } else if (r < 7) {
                op = "stop"
                clock.stop()
                running = false
            } else if (r < 8) {
                op = "reset"
                clock.reset()
                model = Int64(0)
                running = false
            } else {
                var ms = genAdvance(rng, model, halfLenMs, running)
                op = "advance \(ks(ms))"
                time.advance(ms)
                if running { model += ms }
            }
            if clock.isRunning() != running { fail("Property 5 failed: seed=\(ks(seed)) step=\(ks(step)) op=\(ks(op)): isRunning \(ks(clock.isRunning()))") }
            if clock.valueMs() != model { fail("Property 5 failed: seed=\(ks(seed)) step=\(ks(step)) op=\(ks(op)): valueMs \(ks(clock.valueMs())) != model \(ks(model))") }
            var err = check(clock, model, len) ?? check(clock, model, rng.intIn(1, 60))
            if err != nil { fail("Property 5 failed: seed=\(ks(seed)) step=\(ks(step)) op=\(ks(op)): \(ks(err))") }
        }
    }

        func testMatchClockPropertyStoppage() {
        for itv in 0..<ITERATIONS { runSeed(SEED + itv) }
    }
}

// Hoisted from the Kotlin companion object.

private let ITERATIONS = 200
private let STEPS = 25
private let SEED = 5000
private let MIN_MS = Int64(60000)

