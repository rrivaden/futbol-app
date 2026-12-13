package futbol.phone.live

import futbol.core.MatchState
import futbol.core.live.LiveStatus
import futbol.core.live.LiveStatusCodec
import futbol.phone.TestLogger
import futbol.phone.settings.FakeTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FakeLivePort : LivePort {
    val sent = ArrayList<String>()
    var listener: ((ByteArray) -> Unit)? = null
    override fun sendOpen() { sent += "open" }
    override fun sendClose() { sent += "close" }
    override fun addStatusListener(onStatus: (ByteArray) -> Unit) { listener = onStatus }
    override fun removeStatusListener() { listener = null }
}

fun liveStatus(seq: Long, state: MatchState.Id = MatchState.Id.PLAYING, clockMs: Long = 600_000, onPitch: Boolean = true) =
    LiveStatus(seq, state, 1, clockMs, state == MatchState.Id.PLAYING, false, 2_700_000, 0, 1, 0, clockMs, onPitch, 1234.0, 150)

/** Task 6.30, plan D10: lease, validation, seq order and the lastSeq reset. */
class LiveClientTest {
    private val port = FakeLivePort()
    private val time = FakeTime()
    private val log = TestLogger()
    private val client = LiveClient(port, time, log)

    private fun advance(ms: Long) { time.now += ms; client.tick() }
    private fun send(s: LiveStatus) = port.listener!!(LiveStatusCodec.encode(s))

    @Test
    fun leaseOpenEvery10sAndCloseOnPause() {
        client.start()
        assertEquals(listOf("open"), port.sent)
        advance(9_999)
        assertEquals(1, port.sent.size)
        advance(1)
        advance(10_000)
        assertEquals(listOf("open", "open", "open"), port.sent)
        client.stop()
        assertEquals("close", port.sent.last())
        assertNull(port.listener)
        advance(30_000)
        assertEquals(4, port.sent.size)
    }

    @Test
    fun seqNotAboveIgnoredAndRejectedIgnored() {
        client.start()
        send(liveStatus(5, clockMs = 100_000))
        send(liveStatus(5, clockMs = 200_000))
        send(liveStatus(4, clockMs = 300_000))
        assertEquals(100_000L, client.view().shownClockMs)
        port.listener!!("{\"schema\":1,\"seq\":9}".toByteArray())
        assertEquals(100_000L, client.view().shownClockMs)
        assertTrue(log.lines.any { it.startsWith("W/") && it.contains("state") })
        send(liveStatus(6, clockMs = 400_000))
        assertEquals(400_000L, client.view().shownClockMs)
    }

    @Test
    fun thirtySecondsWithoutStatusIsNotConnectedOnMonotonicClock() {
        client.start()
        send(liveStatus(1, clockMs = 60_000))
        advance(29_999)
        assertTrue(client.view().connected)
        assertEquals(89_999L, client.view().shownClockMs)
        advance(1)
        val v = client.view()
        assertFalse(v.connected)
        assertNotNull(v.notConnectedText)
        assertEquals(90_000L, v.shownClockMs)
    }

    @Test
    fun seqResetAfterTimeout() {
        client.start()
        send(liveStatus(50, clockMs = 100_000))
        advance(30_000)
        send(liveStatus(1, clockMs = 5_000))
        assertEquals(5_000L, client.view().shownClockMs)
        assertTrue(client.view().connected)
    }

    @Test
    fun reopenResets() {
        client.start()
        send(liveStatus(50))
        client.stop()
        client.start()
        assertNull(client.view().shownClockMs)
        send(liveStatus(1, clockMs = 7_000))
        assertEquals(7_000L, client.view().shownClockMs)
    }
}
