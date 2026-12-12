package futbol.wear
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
/**
 * Requirements 7.9, 7.10, 7.11 (design "Start gate", UI rule): no start on a block (one toast),
 * one start for two quick presses, no start once the root screen left PreMatch.
 */
class PreMatchStarterTest {
    private var starts = 0
    private val blocks = mutableListOf<StartBlock>()
    private var preMatch = true
    @Test
    fun blockShowsItsToastAndNeverStarts() = runBlocking {
        for (b in StartBlock.entries) {
            val s = PreMatchStarter(this, { b }, { preMatch }, { starts++; true }, { blocks += it })
            s.press()
            yield()
            assertFalse(s.starting.value)
        }
        assertEquals(StartBlock.entries.toList(), blocks)
        assertEquals(0, starts)
    }
    @Test
    fun twoQuickPressesStartOnce() = runBlocking {
        val result = CompletableDeferred<StartBlock?>()
        var gateCalls = 0
        val s = PreMatchStarter(this, { gateCalls++; result.await() }, { preMatch }, { starts++; true }, { blocks += it })
        s.press()
        yield()
        assertTrue(s.starting.value)
        s.press() // ignored while starting
        result.complete(null)
        yield(); yield()
        assertEquals(1, gateCalls)
        assertEquals(1, starts)
        assertFalse(s.starting.value)
        s.press() // a later press (e.g. after "Can't start") is accepted again
        yield(); yield()
        assertEquals(2, starts)
    }
    @Test
    fun noStartWhenPreMatchWasLeftWhileWaiting() = runBlocking {
        val result = CompletableDeferred<StartBlock?>()
        val s = PreMatchStarter(this, { result.await() }, { preMatch }, { starts++; true }, { blocks += it })
        s.press()
        yield()
        preMatch = false // a hold opened Settings
        result.complete(null)
        yield(); yield()
        assertEquals(0, starts)
        assertFalse(s.starting.value)
    }
}
