package futbol.core.testfakes

/**
 * Seeded pseudo-random generator for property tests, ported from garmin/test/Prng.mc so a
 * seed gives the same sequence in both languages.
 *
 * LCG: s' = (s * 1103515245 + 12345) mod 2^31 on a Long state (no overflow: s < 2^31, product
 * < 2^62). The seed is masked to 31 bits. [next] is in [0, 2^31 - 1]. [intIn] uses Int
 * arithmetic, which wraps at 32 bits exactly as the Monkey C Number does.
 */
class Prng(seed: Int) {
    private var s: Long = seed.toLong() and 0x7FFFFFFFL

    /** Next raw value in [0, 2^31 - 1]. */
    fun next(): Int {
        s = (s * 1103515245L + 12345L) % 2147483648L
        return s.toInt()
    }

    /** Integer in [lo, hi] inclusive. Requires lo <= hi. */
    fun intIn(lo: Int, hi: Int): Int = lo + next() % (hi - lo + 1)

    fun bool(): Boolean = next() % 2 == 0

    /** Random element of a non-empty list. */
    fun <T> pick(a: List<T>): T = a[intIn(0, a.size - 1)]
}
