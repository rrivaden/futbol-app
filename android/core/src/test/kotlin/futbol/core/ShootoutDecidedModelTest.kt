package futbol.core

import futbol.core.Shootout.Winner
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/ShootoutDecidedModelTest.mc (exhaustive halves and random splits merged).
//
// Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
// For any Kick counts and results with kh, ka in 0..30, isDecided() equals a reference that,
// when kh <= 5 and ka <= 5, enumerates every outcome of each team's remaining Kicks up to 5 and
// returns true exactly when the same team wins strictly in all of them; otherwise it returns
// true exactly when kh == ka and the scores differ. winner() is the leading team when decided
// and NONE otherwise.
// Validates: Requirements 6.8
//
// The reference enumerates extra goals per team (0..remaining) rather than the 2^r sequences:
// the order of the remaining Kicks does not change the final score.
class ShootoutDecidedModelTest {
    private companion object {
        const val ITERATIONS = 100
        const val MAX_SEQ = 62
        const val SEED = 7000
    }

    private fun refWinner(kh: Int, ka: Int, sh: Int, sa: Int): Winner {
        if (kh <= 5 && ka <= 5) {
            var homeAll = true
            var awayAll = true
            for (eh in 0..5 - kh) {
                for (ea in 0..5 - ka) {
                    val h = sh + eh
                    val a = sa + ea
                    if (!(h > a)) homeAll = false
                    if (!(a > h)) awayAll = false
                }
            }
            return if (homeAll) Winner.HOME else if (awayAll) Winner.AWAY else Winner.NONE
        }
        if (kh == ka && sh != sa) return if (sh > sa) Winner.HOME else Winner.AWAY
        return Winner.NONE
    }

    private fun check(s: Shootout, kh: Int, ka: Int, sh: Int, sa: Int): String? {
        if (s.kicks(true) != kh || s.kicks(false) != ka || s.score(true) != sh || s.score(false) != sa) {
            return "counters ${s.kicks(true)}/${s.kicks(false)} ${s.score(true)}-${s.score(false)} != $kh/$ka $sh-$sa"
        }
        val w = refWinner(kh, ka, sh, sa)
        val decided = w != Winner.NONE
        if (s.isDecided() != decided) return "kh $kh ka $ka $sh-$sa: isDecided ${s.isDecided()} != $decided"
        if (s.winner() != w) return "kh $kh ka $ka $sh-$sa: winner ${s.winner()} != $w"
        return null
    }

    private fun build(kh: Int, ka: Int, sh: Int, sa: Int): Shootout {
        val s = Shootout()
        for (i in 0 until kh) s.add(true, i < sh)
        for (i in 0 until ka) s.add(false, i < sa)
        return s
    }

    @Test
    fun shootoutDecidedExhaustive() {
        for (kh in 0..5) for (ka in 0..5) for (sh in 0..kh) for (sa in 0..ka) {
            check(build(kh, ka, sh, sa), kh, ka, sh, sa)?.let { fail("Property 7 failed: seed=-1 step=0 op=exhaustive $it") }
        }
    }

    // Teams mostly alternate so sudden death with equal counts is common; up to 62 Kicks reach
    // the 30-Kick cap. Checked after every add.
    private fun runSeed(seed: Int) {
        val rng = Prng(seed)
        val s = Shootout()
        var kh = 0
        var ka = 0
        var sh = 0
        var sa = 0
        val pScore = rng.intIn(20, 90)
        var home = rng.bool()
        val n = rng.intIn(0, MAX_SEQ)
        for (step in 0 until n) {
            if (rng.intIn(0, 99) < 20) home = rng.bool()
            val scored = rng.intIn(0, 99) < pScore
            val ok = s.add(home, scored)
            val cap = if (home) kh >= Shootout.MAX_KICKS else ka >= Shootout.MAX_KICKS
            if (ok == cap) fail("Property 7 failed: seed=$seed step=$step op=add($home,$scored) returned $ok at cap $cap")
            if (ok) {
                if (home) {
                    kh += 1
                    sh += if (scored) 1 else 0
                } else {
                    ka += 1
                    sa += if (scored) 1 else 0
                }
            }
            check(s, kh, ka, sh, sa)?.let { fail("Property 7 failed: seed=$seed step=$step op=add($home,$scored): $it") }
            home = !home
        }
    }

    @Test
    fun shootoutDecidedRandom() {
        for (it in 0 until ITERATIONS) runSeed(SEED + it)
    }

    // 3-0 after 3 each decided; 4-3 after 5 each decided; 5-5 then 6-5 after 6 each decided;
    // 6-5 with 6 home and 5 away Kicks not decided.
    @Test
    fun shootoutDecidedExamples() {
        var s = build(3, 3, 3, 0)
        assertTrue(s.isDecided())
        assertEquals(Winner.HOME, s.winner())
        s = build(5, 5, 4, 3)
        assertTrue(s.isDecided())
        assertEquals(Winner.HOME, s.winner())
        s = build(5, 5, 5, 5)
        assertFalse(s.isDecided())
        assertEquals(Winner.NONE, s.winner())
        s.add(true, true)
        assertFalse(s.isDecided())
        s.add(false, false)
        assertTrue(s.isDecided())
        assertEquals(Winner.HOME, s.winner())
    }

    @Test
    fun winnerEnumOrderMatchesGarmin() {
        assertEquals(listOf("NONE", "HOME", "AWAY"), Winner.entries.map { it.name })
    }
}
