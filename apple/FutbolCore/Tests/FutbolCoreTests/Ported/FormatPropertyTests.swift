// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/FormatPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/FormatPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 18: Time formatting
// For any ms >= 0, Format.mmss(ms) matches ^\d{2,}:[0-5]\d$, and parsing $0 back gives
// floor(ms/1000) seconds. Format.plusMmss(ms) is "+" + mmss(ms), and Format.mmss(nil) is "--".
// **Validates: Requirements 2.4, 3.6, 4.3**
//
// Feature: futbol-activity-tracker, Property 26: Count-down clock display
// **Validates: Requirements 3.11**
final class FormatPropertyTests: XCTestCase {


    // Sub-minute, match-length, three hours, or the full Garmin Number range.
    private func genMs(_ rng: Prng) -> Int64 { return { () in switch rng.intIn(0, 3) {
        case 0:
            return rng.intIn(0, 60999).toLong()
        case 1:
            return rng.intIn(0, 7200000).toLong()
        case 2:
            return rng.intIn(0, 10800000).toLong()
        default:
            return rng.next().toLong()
    } }() }

    private func parseMmss(_ s: String) -> Int64? {
        guard MMSS.matches(s) else { return nil }
        let parts = s.split(separator: ":")
        return Int64(parts[0])! * 60 + Int64(parts[1])!
    }

    private func checkOne(_ ms: Int64, _ seed: Int, _ step: Int) {
        var s = Format.mmss(ms)
        var parsed = parseMmss(s)
        if (parsed == nil || parsed != ms / 1000) {
            fail("Property 18 failed: seed=\(ks(seed)) step=\(ks(step)) op=mmss ms=\(ks(ms)) mmss=\"\(ks(s))\"")
        }
        var p = Format.plusMmss(ms)
        if p != "+\(ks(s))" { fail("Property 18 failed: seed=\(ks(seed)) step=\(ks(step)) op=plusMmss ms=\(ks(ms)) got=\"\(ks(p))\"") }
    }

    private func runSeed(_ seed: Int) {
        var rng = Prng(seed)
        for step in 0..<STEPS_PER_SEED { checkOne(genMs(rng), seed, step) }
    }

        func testFormatTimeProperty() {
        var edges = [Int64(0), 1, 999, 1000, 59999, 60000, 599999, 600000, 5999999, 6000000, 6303000, 2147483647]
        edges.forEachIndexed { i, ms in checkOne(ms, -1, i) }
        assertEquals("--", Format.mmss(nil))
        for seed in FIRST_SEED...LAST_SEED { runSeed(seed) }
    }

    // For any Half Length and any increasing Match Clock sequence: count up shows clockMs;
    // count down below Half Length shows the remaining time rounded up to the second ("45:00"
    // at kickoff), never increasing; at or after Half Length $0 equals the count-up value.
    private func runCountdownSeed(_ seed: Int) {
        var rng = Prng(seed)
        var halfMs = rng.intIn(1, 60) * Int64(60000)
        assertEquals(Format.mmss(halfMs), Format.mmss(Format.displayClockMs(0, halfMs, true)), "seed=\(ks(seed)) step=0 op=kickoff")
        var prev = halfMs + 1000
        var clock = Int64(0)
        var step = 0
        while (clock < halfMs + 600000) {
            var up = Format.displayClockMs(clock, halfMs, false)
            var down = Format.displayClockMs(clock, halfMs, true)
            var counting = Format.isCountingDown(clock, halfMs, true)
            var msg: String? = nil
            if (up != clock) {
                msg = "count up \(ks(up))"
            } else if (clock < halfMs) {
                var left = halfMs - clock
                var want = ((left + 999) / 1000) * 1000
                msg = { () in if (down != want || !counting) {
                    return "count down \(ks(down)) want \(ks(want))"
                } else if (down > prev) {
                    return "count down increased \(ks(prev)) -> \(ks(down))"
                } else if (down < left || down - left >= 1000) {
                    return "not (ceil, the) second: \(ks(down)) for \(ks(left))"
                } else {
                    return nil
                } }()
                prev = down
            } else if (down != up || counting) {
                msg = "after half \(ks(down)) != count up \(ks(up))"
            }
            if msg != nil { fail("Property 26 failed: seed=\(ks(seed)) step=\(ks(step)) op=display half=\(ks(halfMs)) clock=\(ks(clock)): \(ks(msg))") }
            clock += rng.intIn(1, 90000)
            step += 1
        }
        if (Format.displayClockMs(halfMs, halfMs, true) != halfMs || Format.displayClockMs(halfMs - 1, halfMs, true) != Int64(1000)) {
            fail("Property 26 failed: seed=\(ks(seed)) step=\(ks(step)) op=boundary")
        }
    }

        func testFormatCountdownProperty() {
        for seed in COUNTDOWN_SEED..<COUNTDOWN_SEED + COUNTDOWN_SEEDS { runCountdownSeed(seed) }
    }
}

// Hoisted from the Kotlin companion object.

private let STEPS_PER_SEED = 60
private let FIRST_SEED = 1
private let LAST_SEED = 4 // 4 x 60 = 240 iterations (Garmin tests A and B merged)
private let COUNTDOWN_SEED = 2600
private let COUNTDOWN_SEEDS = 100 // Garmin 40, (raised, 100)
private let MMSS = Regex(#"^(\d{2,}):([0-5]\d)$"#)

