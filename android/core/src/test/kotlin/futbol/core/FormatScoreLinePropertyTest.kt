package futbol.core

import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/FormatScoreLinePropertyTest.mc.
//
// Feature: extra-time-and-penalties, Property 15: Score line format
// For any Match score home, away (or null when score tracking is off) and Shootout Score ph,
// pa in 0..30 (or null when no Shootout), Format.scoreLine returns "home-away" with no
// Shootout, "home-away (ph-pa pen)" with both, "Pens ph-pa" with only a Shootout, and null
// with neither. A pair counts only when both values are non-null. The result is ASCII only.
// Validates: Requirements 7.3, 7.4
//
// Each iteration builds its own Prng from (base seed + iteration), so a logged seed replays.
class FormatScoreLinePropertyTest {
    private companion object {
        const val ITERATIONS = 100
        const val SEED = 15000
    }

    // null (1/5), 0 (1/5), or uniform 0..30 (3/5).
    private fun nullableScore(rng: Prng): Int? = when (rng.intIn(0, 4)) {
        0 -> null
        1 -> 0
        else -> rng.intIn(0, 30)
    }

    private fun ref(h: Int?, a: Int?, ph: Int?, pa: Int?): String? = when {
        h != null && a != null && ph != null && pa != null -> "$h-$a ($ph-$pa pen)"
        h != null && a != null -> "$h-$a"
        ph != null && pa != null -> "Pens $ph-$pa"
        else -> null
    }

    private fun check(h: Int?, a: Int?, ph: Int?, pa: Int?): String? {
        val got = Format.scoreLine(h, a, ph, pa)
        val want = ref(h, a, ph, pa)
        if (got != want) return "scoreLine($h, $a, $ph, $pa) $got != $want"
        if (got != null && got.any { it.code > 127 }) return "scoreLine($h, $a, $ph, $pa) non-ASCII: $got"
        return null
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val h = nullableScore(rng)
        val a = nullableScore(rng)
        val ph = nullableScore(rng)
        val pa = nullableScore(rng)
        check(h, a, ph, pa)?.let { fail("Property 15 failed: seed=$seed step=0 op=scoreLine: $it") }
    }

    @Test
    fun scoreLineRandom() {
        for (it in 0 until ITERATIONS) runSeed(SEED + it)
    }

    @Test
    fun scoreLineEdges() {
        val cases = listOf<List<Any?>>(
            listOf(0, 0, null, null, "0-0"),
            listOf(0, 0, 0, 0, "0-0 (0-0 pen)"),
            listOf(null, null, 0, 0, "Pens 0-0"),
            listOf(30, 30, 30, 30, "30-30 (30-30 pen)"),
            listOf(2, 2, 4, 3, "2-2 (4-3 pen)"),
            listOf(2, 2, 4, null, "2-2"),
            listOf(2, 2, null, 3, "2-2"),
            listOf(2, null, 4, 3, "Pens 4-3"),
            listOf(null, 2, 4, 3, "Pens 4-3"),
            listOf(2, null, 4, null, null),
            listOf(null, null, null, null, null),
        )
        cases.forEachIndexed { i, c ->
            val h = c[0] as Int?
            val a = c[1] as Int?
            val ph = c[2] as Int?
            val pa = c[3] as Int?
            val got = Format.scoreLine(h, a, ph, pa)
            if (got != c[4]) fail("Property 15 failed: case $i: $got != ${c[4]}")
            check(h, a, ph, pa)?.let { fail("Property 15 failed: case $i: $it") }
        }
    }
}
