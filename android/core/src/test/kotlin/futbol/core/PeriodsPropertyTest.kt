package futbol.core

import futbol.core.Periods.BreakKind
import futbol.core.Periods.EndKind
import futbol.core.Periods.Kind
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

// Port of garmin/test/PeriodsPropertyTest.mc.
//
// Feature: extra-time-and-penalties, Property 2: One Period-naming rule
// For any n in 1..4 and Period p in 1..n+2: Periods.kind is ET_1 for p == n + 1, ET_2 for
// p == n + 2, and for p <= n the kind Renderer.periodName picked (HALF_1 / HALF_2 when n <= 2,
// else PERIOD_N); Periods.label is "ET1" / "ET2" for ET Halves and equals Format.periodLabel
// for p <= n. endKind and breakKind match their tables, with no Knockout input. lengthMin
// returns the ET Length exactly when p > n.
// Validates: Requirements 2.1, 2.4, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3
//
// The (n, p) space has 18 points, so it is checked exhaustively. lengthMin is also checked
// over seeded random minutes; each iteration builds its own Prng from (base seed + iteration).
class PeriodsPropertyTest {
    private companion object {
        const val ITERATIONS = 100
        const val SEED = 2000
    }

    private fun refLabel(p: Int, n: Int): String = if (n <= 2) "${p}H" else "P$p"

    private fun refKind(p: Int, n: Int): Kind = when {
        n <= 2 && p == 1 -> Kind.HALF_1
        n <= 2 && p == 2 -> Kind.HALF_2
        else -> Kind.PERIOD_N
    }

    private fun refEnd(p: Int, n: Int): EndKind = when {
        p < n -> EndKind.END_HALF_TIME
        p == n -> EndKind.END_FULL_TIME
        p == n + 1 -> EndKind.END_ET_HALF_TIME
        else -> EndKind.END_OF_ET
    }

    // Defined for p in 1..n+1: a break follows those Periods.
    private fun refBreak(p: Int, n: Int): BreakKind = when {
        p < n -> BreakKind.BREAK_HALF_TIME
        p == n -> BreakKind.BREAK_ET
        else -> BreakKind.BREAK_ET_HALF_TIME
    }

    private fun checkNaming(p: Int, n: Int): String? {
        val where = "n $n p $p: "
        val k = if (p <= n) refKind(p, n) else if (p == n + 1) Kind.ET_1 else Kind.ET_2
        if (Periods.kind(p, n) != k) return where + "kind ${Periods.kind(p, n)} != $k"
        val l = if (p <= n) refLabel(p, n) else if (p == n + 1) "ET1" else "ET2"
        if (Periods.label(p, n) != l) return where + "label ${Periods.label(p, n)} != $l"
        if (Periods.endKind(p, n) != refEnd(p, n)) return where + "endKind ${Periods.endKind(p, n)} != ${refEnd(p, n)}"
        if (p <= n + 1 && Periods.breakKind(p, n) != refBreak(p, n)) {
            return where + "breakKind ${Periods.breakKind(p, n)} != ${refBreak(p, n)}"
        }
        return null
    }

    private fun checkLength(p: Int, n: Int, halfMin: Int, etMin: Int): String? {
        val want = if (p > n) etMin else halfMin
        val got = Periods.lengthMin(p, n, halfMin, etMin)
        return if (got != want) "n $n p $p half $halfMin et $etMin: lengthMin $got != $want" else null
    }

    @Test
    fun periodsNamingExhaustive() {
        for (n in 1..4) {
            for (p in 1..n + 2) {
                val err = checkNaming(p, n) ?: checkLength(p, n, 45, 15)
                if (err != null) fail("Property 2 failed: seed=-1 step=$p op=naming $err")
            }
        }
    }

    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val n = rng.intIn(1, 4)
        val halfMin = rng.intIn(1, 60)
        val etMin = rng.intIn(5, 30)
        for (p in 1..n + 2) {
            checkLength(p, n, halfMin, etMin)?.let { fail("Property 2 failed: seed=$seed step=$p op=lengthMin $it") }
        }
    }

    @Test
    fun periodsLengthRandom() {
        for (it in 0 until ITERATIONS) runSeed(SEED + it)
    }

    @Test
    fun periodsLabelExamples() {
        assertEquals("1H", Periods.label(1, 2))
        assertEquals("2H", Periods.label(2, 2))
        assertEquals("P3", Periods.label(3, 3))
        assertEquals("ET1", Periods.label(3, 2))
        assertEquals("ET2", Periods.label(4, 2))
    }

    // Enum order is the Garmin declaration order (ordinal-based ports rely on it).
    @Test
    fun enumOrderMatchesGarmin() {
        assertEquals(listOf("HALF_1", "HALF_2", "PERIOD_N", "ET_1", "ET_2"), Kind.entries.map { it.name })
        assertEquals(listOf("BREAK_HALF_TIME", "BREAK_ET", "BREAK_ET_HALF_TIME", "BREAK_FULL_TIME"), BreakKind.entries.map { it.name })
        assertEquals(listOf("END_HALF_TIME", "END_FULL_TIME", "END_ET_HALF_TIME", "END_OF_ET"), EndKind.entries.map { it.name })
    }
}
