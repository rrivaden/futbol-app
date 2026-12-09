package futbol.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

// Port of garmin/test/ScoreTrackerSanityTest.mc (task 4.8). The score property (Property 16)
// is exercised through MatchController in 4.4.
class ScoreTrackerSanityTest {
    private fun assertScore(s: ScoreTracker, home: Int, away: Int) {
        assertEquals(home, s.home(), "home")
        assertEquals(away, s.away(), "away")
    }

    @Test
    fun scoreTrackerSanityTest() {
        val s = ScoreTracker()
        assertScore(s, 0, 0)
        assertFalse(s.undo())
        assertScore(s, 0, 0)
        s.addGoal(true)
        s.addGoal(false)
        s.addGoal(true)
        assertScore(s, 2, 1)
        assertTrue(s.undo())
        assertScore(s, 1, 1)
        assertTrue(s.undo())
        assertScore(s, 1, 0)
        assertTrue(s.undo())
        assertScore(s, 0, 0)
        assertFalse(s.undo())
    }

    // At the 255 cap addGoal for that side is a no-op; the other side is unaffected and undo
    // removes the last goal actually recorded.
    @Test
    fun scoreTrackerCapTest() {
        val s = ScoreTracker()
        repeat(255) { s.addGoal(true) }
        assertScore(s, 255, 0)
        s.addGoal(true)
        assertScore(s, 255, 0)
        s.addGoal(false)
        assertScore(s, 255, 1)
        s.addGoal(true)
        assertScore(s, 255, 1)
        assertTrue(s.undo())
        assertScore(s, 255, 0)
        assertTrue(s.undo())
        assertScore(s, 254, 0)
    }
}
