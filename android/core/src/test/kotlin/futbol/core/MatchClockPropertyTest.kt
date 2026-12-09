package futbol.core

import futbol.core.testfakes.FakeTime
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchClockPropertyTest.mc.
//
// Feature: futbol-activity-tracker, Property 5: Stoppage Time formula
// For any clock value c >= 0 and Half Length L in [1,60], stoppageMs(L) = max(0, c - L*60000),
// and the stoppage counter is displayed iff the result is > 0.
// Validates: Requirements 2.4, 4.3
//
// Each iteration drives a MatchClock (on a FakeTime) through a random sequence of start /
// stop / advance / reset steps and checks it against a reference model after every step.
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
class MatchClockPropertyTest {
    private companion object {
        const val ITERATIONS = 200
        const val STEPS = 25
        const val SEED = 5000
        const val MIN_MS = 60000L
    }

    // Small, up to 10 min, or landing the model clock on / next to the Half Length boundary.
    private fun genAdvance(rng: Prng, model: Long, halfLenMs: Long, running: Boolean): Long {
        val kind = rng.intIn(0, 3)
        return when {
            kind == 0 -> rng.intIn(0, 5000).toLong()
            kind == 1 -> rng.intIn(0, 10 * 60000).toLong()
            running && model < halfLenMs + 1 -> {
                val target = halfLenMs + rng.intIn(-1, 1)
                if (target > model) target - model else 0L
            }
            else -> rng.intIn(0, 90000).toLong()
        }
    }

    private fun check(clock: MatchClock, model: Long, len: Int): String? {
        val expected = maxOf(0L, model - len * MIN_MS)
        val s = clock.stoppageMs(len)
        if (s != expected) return "L $len c $model: stoppageMs $s != $expected"
        val shown = s > 0
        if (shown != (model > len * MIN_MS)) return "L $len c $model: shown $shown but past half ${model > len * MIN_MS}"
        if (shown && Format.plusMmss(s) != "+" + Format.mmss(s)) return "L $len c $model: text ${Format.plusMmss(s)}"
        return null
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val time = FakeTime(rng.intIn(0, 1000000).toLong())
        val clock = MatchClock(time)
        val len = rng.intIn(1, 60)
        val halfLenMs = len * MIN_MS
        var model = 0L
        var running = false
        check(clock, model, len)?.let { fail("Property 5 failed: seed=$seed step=0 op=initial: $it") }
        for (step in 1..STEPS) {
            val r = rng.intIn(0, 19)
            val op: String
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
                model = 0L
                running = false
            } else {
                val ms = genAdvance(rng, model, halfLenMs, running)
                op = "advance $ms"
                time.advance(ms)
                if (running) model += ms
            }
            if (clock.isRunning() != running) fail("Property 5 failed: seed=$seed step=$step op=$op: isRunning ${clock.isRunning()}")
            if (clock.valueMs() != model) fail("Property 5 failed: seed=$seed step=$step op=$op: valueMs ${clock.valueMs()} != model $model")
            val err = check(clock, model, len) ?: check(clock, model, rng.intIn(1, 60))
            if (err != null) fail("Property 5 failed: seed=$seed step=$step op=$op: $err")
        }
    }

    @Test
    fun matchClockPropertyStoppage() {
        for (it in 0 until ITERATIONS) runSeed(SEED + it)
    }
}
