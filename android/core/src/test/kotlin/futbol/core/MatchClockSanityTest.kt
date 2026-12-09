package futbol.core

import futbol.core.testfakes.FakeTime
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

// Port of garmin/test/MatchClockSanityTest.mc (task 4.1).
class MatchClockSanityTest {
    @Test
    fun matchClockSanityTest() {
        val t = FakeTime(1000)
        val c = MatchClock(t)
        assertFalse(c.isRunning())
        assertEquals(0L, c.valueMs())
        assertEquals(0L, c.stoppageMs(1))
        c.start()
        t.advance(30000)
        assertTrue(c.isRunning())
        assertEquals(30000L, c.valueMs())
        c.start() // repeated start keeps the running value
        t.advance(30000)
        assertEquals(60000L, c.valueMs())
        assertEquals(0L, c.stoppageMs(1))
        t.advance(5000)
        assertEquals(5000L, c.stoppageMs(1))
        c.stop()
        t.advance(10000)
        assertFalse(c.isRunning())
        assertEquals(65000L, c.valueMs())
        c.stop() // repeated stop changes nothing
        assertEquals(65000L, c.valueMs())
        c.start() // continues from the frozen value (Req 6.8)
        assertEquals(65000L, c.valueMs())
        t.advance(1000)
        assertEquals(66000L, c.valueMs())
        assertEquals(6000L, c.stoppageMs(1))
        assertEquals(0L, c.stoppageMs(60))
        c.reset()
        assertFalse(c.isRunning())
        assertEquals(0L, c.valueMs())
    }

    // Long ms: a value past the Garmin 32-bit Number range (about 24.8 days) does not wrap.
    @Test
    fun matchClockLongRange() {
        val t = FakeTime(3_000_000_000L)
        val c = MatchClock(t)
        c.start()
        t.advance(2_500_000_000L)
        assertEquals(2_500_000_000L, c.valueMs())
        assertEquals(2_500_000_000L - 60 * 60000L, c.stoppageMs(60))
    }
}
