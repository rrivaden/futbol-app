package futbol.core

import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// Port of garmin/test/FormatPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 18: Time formatting
// For any ms >= 0, Format.mmss(ms) matches ^\d{2,}:[0-5]\d$, and parsing it back gives
// floor(ms/1000) seconds. Format.plusMmss(ms) is "+" + mmss(ms), and Format.mmss(null) is "--".
// **Validates: Requirements 2.4, 3.6, 4.3**
//
// Feature: futbol-activity-tracker, Property 26: Count-down clock display
// **Validates: Requirements 3.11**
class FormatPropertyTest {
    private companion object {
        const val STEPS_PER_SEED = 60
        const val FIRST_SEED = 1
        const val LAST_SEED = 4 // 4 x 60 = 240 iterations (Garmin tests A and B merged)
        const val COUNTDOWN_SEED = 2600
        const val COUNTDOWN_SEEDS = 100 // Garmin 40, raised to 100
        val MMSS = Regex("""^(\d{2,}):([0-5]\d)$""")
    }

    // Sub-minute, match-length, three hours, or the full Garmin Number range.
    private fun genMs(rng: Prng): Long = when (rng.intIn(0, 3)) {
        0 -> rng.intIn(0, 60999).toLong()
        1 -> rng.intIn(0, 7200000).toLong()
        2 -> rng.intIn(0, 10800000).toLong()
        else -> rng.next().toLong()
    }

    private fun parseMmss(s: String): Long? {
        val m = MMSS.matchEntire(s) ?: return null
        return m.groupValues[1].toLong() * 60 + m.groupValues[2].toLong()
    }

    private fun checkOne(ms: Long, seed: Int, step: Int) {
        val s = Format.mmss(ms)
        val parsed = parseMmss(s)
        if (parsed == null || parsed != ms / 1000) {
            fail("Property 18 failed: seed=$seed step=$step op=mmss ms=$ms mmss=\"$s\"")
        }
        val p = Format.plusMmss(ms)
        if (p != "+$s") fail("Property 18 failed: seed=$seed step=$step op=plusMmss ms=$ms got=\"$p\"")
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        for (step in 0 until STEPS_PER_SEED) checkOne(genMs(rng), seed, step)
    }

    @Test
    fun formatTimeProperty() {
        val edges = listOf(0L, 1, 999, 1000, 59999, 60000, 599999, 600000, 5999999, 6000000, 6303000, 2147483647)
        edges.forEachIndexed { i, ms -> checkOne(ms, -1, i) }
        assertEquals("--", Format.mmss(null))
        for (seed in FIRST_SEED..LAST_SEED) runSeed(seed)
    }

    // For any Half Length and any increasing Match Clock sequence: count up shows clockMs;
    // count down below Half Length shows the remaining time rounded up to the second ("45:00"
    // at kickoff), never increasing; at or after Half Length it equals the count-up value.
    private fun runCountdownSeed(seed: Int) {
        val rng = Prng(seed)
        val halfMs = rng.intIn(1, 60) * 60000L
        assertEquals(Format.mmss(halfMs), Format.mmss(Format.displayClockMs(0, halfMs, true)), "seed=$seed step=0 op=kickoff")
        var prev = halfMs + 1000
        var clock = 0L
        var step = 0
        while (clock < halfMs + 600000) {
            val up = Format.displayClockMs(clock, halfMs, false)
            val down = Format.displayClockMs(clock, halfMs, true)
            val counting = Format.isCountingDown(clock, halfMs, true)
            var msg: String? = null
            if (up != clock) {
                msg = "count up $up"
            } else if (clock < halfMs) {
                val left = halfMs - clock
                val want = ((left + 999) / 1000) * 1000
                msg = when {
                    down != want || !counting -> "count down $down want $want"
                    down > prev -> "count down increased $prev -> $down"
                    down < left || down - left >= 1000 -> "not ceil to the second: $down for $left"
                    else -> null
                }
                prev = down
            } else if (down != up || counting) {
                msg = "after half $down != count up $up"
            }
            if (msg != null) fail("Property 26 failed: seed=$seed step=$step op=display half=$halfMs clock=$clock: $msg")
            clock += rng.intIn(1, 90000)
            step++
        }
        if (Format.displayClockMs(halfMs, halfMs, true) != halfMs || Format.displayClockMs(halfMs - 1, halfMs, true) != 1000L) {
            fail("Property 26 failed: seed=$seed step=$step op=boundary")
        }
    }

    @Test
    fun formatCountdownProperty() {
        for (seed in COUNTDOWN_SEED until COUNTDOWN_SEED + COUNTDOWN_SEEDS) runCountdownSeed(seed)
    }
}
