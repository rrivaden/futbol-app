package futbol.core.testfakes

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

// Port of garmin/test/PrngTest.mc plus pinned sequences. The expected values were computed
// outside both languages by an independent re-implementation of the Monkey C arithmetic in
// garmin/test/Prng.mc (Long state, `seed.toLong() & 0x7FFFFFFF`, `% 2147483648`; intIn in
// 32-bit wrapping Number arithmetic with truncated `%`). Seed 1 matches the values the
// Garmin test hand-computes (1103527590, 377401575).
class PrngTest {
    private fun first(seed: Int, n: Int = 5): List<Int> {
        val p = Prng(seed)
        return List(n) { p.next() }
    }

    @Test
    fun knownFirstValuesMatchGarmin() {
        assertEquals(listOf(1103527590, 377401575, 662824084, 1147902781, 2035015474), first(1))
        assertEquals(listOf(1250496027, 1116302264, 1000676753, 1668674806, 908095735), first(42))
        assertEquals(listOf(12345, 1406932606, 654583775, 1449466924, 229283573), first(0))
        assertEquals(listOf(1406932606, 654583775, 1449466924, 229283573, 1109335178), first(12345))
    }

    @Test
    fun seedIsMaskedTo31Bits() {
        // -1 masks to 2^31 - 1 and Int.MIN_VALUE masks to 0.
        val maxSeq = listOf(1043980748, 288979989, 646343466, 1751031067, 571035320)
        assertEquals(maxSeq, first(-1))
        assertEquals(maxSeq, first(Int.MAX_VALUE))
        assertEquals(first(0), first(Int.MIN_VALUE))
    }

    @Test
    fun boundedHelpersPinned() {
        val dice = Prng(7)
        assertEquals(listOf(1, 4, 5, 4, 1, 2, 1, 4, 1, 4), List(10) { dice.intIn(1, 6) })
        val sym = Prng(1000)
        assertEquals(listOf(-2, -1, -3, 5, 5, -1, 4, -1, -4, 5), List(10) { sym.intIn(-5, 5) })
        val b = Prng(99)
        assertEquals(List(10) { it % 2 == 0 }, List(10) { b.bool() })
    }

    @Test
    fun intInWrapsAt32BitsAsMonkeyC() {
        // hi - lo + 1 = 2^31 + 1 wraps to -2147483647; truncated % keeps the dividend's sign,
        // so the result is next() - 1 (raw seed 3: 1163074432, 465823161, ...).
        val p = Prng(3)
        assertEquals(listOf(1163074431, 465823160, 679304701, 544774494), List(4) { p.intIn(-1, Int.MAX_VALUE) })
    }

    @Test
    fun sameSeedSameSequence() {
        assertEquals(first(42, 200), first(42, 200))
    }

    @Test
    fun differentSeedsDiffer() {
        assertNotEquals(first(1, 10), first(2, 10))
    }

    @Test
    fun nextNonNegative() {
        for (seed in listOf(0, 1, -1, Int.MIN_VALUE, Int.MAX_VALUE, 12345)) {
            val p = Prng(seed)
            repeat(200) { i -> val v = p.next(); assertTrue(v >= 0, "seed=$seed step=$i gave $v") }
        }
    }

    @Test
    fun intInWithinBounds() {
        val ranges = listOf(0 to 0, 0 to 1, -5 to 5, 1 to 40, -100 to -90, 0 to 1_000_000)
        for ((lo, hi) in ranges) {
            for (seed in 1000 until 1020) {
                val p = Prng(seed)
                repeat(50) { i ->
                    val v = p.intIn(lo, hi)
                    assertTrue(v in lo..hi, "intIn($lo,$hi) seed=$seed step=$i gave $v")
                }
            }
        }
    }

    @Test
    fun intInHitsBothEnds() {
        val p = Prng(7)
        val seen = List(500) { p.intIn(1, 6) }.toSet()
        assertTrue(1 in seen && 6 in seen, "seen=$seen")
    }

    @Test
    fun boolAndPick() {
        val p = Prng(99)
        val trues = List(200) { p.bool() }.count { it }
        assertTrue(trues in 1..199, "trues=$trues")
        val items = listOf("a", "b", "c")
        repeat(100) { assertTrue(p.pick(items) in items) }
    }
}
