package futbol.wear.recovery

import futbol.wear.sync.Outbox
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.UUID
import kotlin.random.Random

/** Task 5.9 (Requirement 4.6, plan finding 4): the Match id is a stable name-based UUID of the kickoff epoch. */
class MatchIdsTest {
    @Test
    fun sameKickoffGivesTheSameValidVersion5Uuid() {
        val a = MatchIds.fromKickoff(1_700_000_000_000L)
        assertEquals(a, MatchIds.fromKickoff(1_700_000_000_000L))
        assertTrue(Outbox.isValidId(a))
        assertEquals(5, UUID.fromString(a).version())
        assertNotEquals(a, MatchIds.fromKickoff(1_700_000_000_001L))
    }

    @Test
    fun randomKickoffsAreStableAndDistinct() {
        val r = Random(59)
        val epochs = List(500) { r.nextLong(0L, 4_000_000_000_000L) }.distinct()
        val ids = epochs.map(MatchIds::fromKickoff)
        assertEquals(ids, epochs.map(MatchIds::fromKickoff))
        assertEquals(epochs.size, ids.toSet().size)
        assertTrue(ids.all(Outbox::isValidId))
    }
}
