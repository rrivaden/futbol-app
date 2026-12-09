package futbol.core

import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/ShootoutPropertyTest.mc (the ten Property 6 watchdog splits are merged).
//
// Feature: extra-time-and-penalties, Property 5: Kick then undo restores the Shootout
// For any Kick sequence (random team and result, length 0..70 so caps are reached) and any
// further Kick that is accepted, undo() restores kicks, score and kickAt for both teams.
// undo() on an empty Shootout returns false and changes nothing.
// Validates: Requirements 5.5, 5.6, 5.12
//
// Feature: extra-time-and-penalties, Property 6: Shootout invariants
// For any Kick sequence in any team order with random undo() calls mixed in, after every step
// the counters equal the counts over a reference list, kickAt matches the reference for every
// index, score <= kicks <= 30 per team, size() == kicks(true) + kicks(false), add returns
// false exactly when the team already had 30 Kicks, and undo returns false exactly when the
// reference list is empty.
// Validates: Requirements 5.5, 5.6, 5.7, 5.8, 5.12, 5.13
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing seed replays.
class ShootoutPropertyTest {
    private companion object {
        const val ITERATIONS = 100
        const val MAX_SEQ = 70
        const val SEED_P5 = 5000
        const val SEED_P6 = 6000
    }

    // Per-team snapshot: [kicks, score, kickAt 0..kicks].
    private fun snapshot(s: Shootout, home: Boolean): List<Int> {
        val k = s.kicks(home)
        val out = mutableListOf(k, s.score(home))
        for (i in 0..k) out.add(if (s.kickAt(home, i)) 1 else 0)
        return out
    }

    private fun runP5Seed(seed: Int) {
        val rng = Prng(seed)
        val s = Shootout()
        val pHome = rng.intIn(10, 90)
        val n = rng.intIn(0, MAX_SEQ)
        for (step in 0 until n) s.add(rng.intIn(0, 99) < pHome, rng.bool())
        val beforeH = snapshot(s, true)
        val beforeA = snapshot(s, false)
        val beforeSize = s.size()
        val home = rng.bool()
        val full = s.kicks(home) >= Shootout.MAX_KICKS
        val ok = s.add(home, rng.bool())
        if (ok == full) fail("Property 5 failed: seed=$seed step=$n op=add returned $ok at cap $full")
        if (ok && !s.undo()) fail("Property 5 failed: seed=$seed step=$n op=undo returned false after an accepted Kick")
        if (beforeH != snapshot(s, true) || beforeA != snapshot(s, false) || s.size() != beforeSize) {
            fail("Property 5 failed: seed=$seed step=$n op=undo state not restored (size ${s.size()} != $beforeSize)")
        }
    }

    private fun check(s: Shootout, refH: List<Boolean>, refA: List<Boolean>): String? {
        for (t in 0 until 2) {
            val home = t == 0
            val ref = if (home) refH else refA
            val scored = ref.count { it }
            val k = s.kicks(home)
            val sc = s.score(home)
            if (k != ref.size || sc != scored) return "team $t: kicks/score $k/$sc != ${ref.size}/$scored"
            if (sc > k || k > Shootout.MAX_KICKS) return "team $t: score $sc kicks $k out of bounds"
            for (i in ref.indices) {
                if (s.kickAt(home, i) != ref[i]) return "team $t: kickAt($i) != ${ref[i]}"
            }
            if (s.kickAt(home, ref.size)) return "team $t: kickAt past end is true"
        }
        if (s.size() != s.kicks(true) + s.kicks(false)) return "size ${s.size()} != ${s.kicks(true)} + ${s.kicks(false)}"
        return null
    }

    private fun runP6Seed(seed: Int) {
        val rng = Prng(seed)
        val s = Shootout()
        val refH = ArrayList<Boolean>()
        val refA = ArrayList<Boolean>()
        val order = ArrayList<Boolean>() // team of each accepted Kick, in Kick order
        val pHome = rng.intIn(10, 90)
        val pUndo = rng.intIn(0, 15)
        val n = rng.intIn(0, MAX_SEQ)
        for (step in 0 until n) {
            val op: String
            if (rng.intIn(0, 99) < pUndo) {
                op = "undo"
                val undone = s.undo()
                val expected = order.isNotEmpty()
                if (undone != expected) fail("Property 6 failed: seed=$seed step=$step op=undo returned $undone")
                if (expected) {
                    val last = order.removeAt(order.size - 1)
                    if (last) refH.removeAt(refH.size - 1) else refA.removeAt(refA.size - 1)
                }
            } else {
                val home = rng.intIn(0, 99) < pHome
                val scored = rng.bool()
                op = "add($home,$scored)"
                val ok = s.add(home, scored)
                val ref = if (home) refH else refA
                val full = ref.size >= Shootout.MAX_KICKS
                if (ok == full) fail("Property 6 failed: seed=$seed step=$step op=$op returned $ok at cap $full")
                if (ok) {
                    ref.add(scored)
                    order.add(home)
                }
            }
            check(s, refH, refA)?.let { fail("Property 6 failed: seed=$seed step=$step op=$op: $it") }
        }
    }

    @Test
    fun shootoutUndoRestores() {
        for (it in 0 until ITERATIONS) runP5Seed(SEED_P5 + it)
    }

    @Test
    fun shootoutInvariants() {
        for (it in 0 until ITERATIONS) runP6Seed(SEED_P6 + it)
    }

    // undo() on an empty Shootout returns false and changes nothing; the 31st Kick for a team
    // is ignored and the other team can still kick.
    @Test
    fun shootoutExamples() {
        val s = Shootout()
        assertFalse(s.undo())
        assertEquals(0, s.size())
        assertEquals(0, s.kicks(true))
        assertEquals(0, s.kicks(false))
        repeat(Shootout.MAX_KICKS) { assertTrue(s.add(true, true), "home Kick ${it + 1}") }
        assertFalse(s.add(true, false))
        assertEquals(30, s.kicks(true))
        assertEquals(30, s.score(true))
        assertEquals(30, s.size())
        assertTrue(s.add(false, false))
        assertEquals(1, s.kicks(false))
        assertEquals(31, s.size())
    }
}
