package futbol.wear.live
import futbol.core.TimeSource
import futbol.core.live.LiveStatusCodec
import futbol.wear.ongoing.TestMatch
import futbol.wear.sync.SyncLog
import futbol.wear.sync.WatchContract
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
/** Fake MessageClient/CapabilityClient: records each status, listener added or removed, send result set by [sendOk]. */
class FakeLivePort(var sendOk: Boolean = true) : LivePort {
    val sent = mutableListOf<ByteArray>()
    var listener: ((String) -> Unit)? = null
    var removed = 0
    override fun sendStatus(bytes: ByteArray, done: (Boolean) -> Unit) { sent += bytes; done(sendOk) }
    override fun addLeaseListener(onMessage: (path: String) -> Unit) { listener = onMessage }
    override fun removeLeaseListener() { listener = null; removed++ }
    fun message(path: String) = listener!!.invoke(path)
}
/** Task 6.29, design "Testing the decision 3 C features" (Live view, fake MessageClient). */
class LiveSenderTest {
    private val m = TestMatch(clockDown = false)
    private val time = object : TimeSource {
        override fun nowMs() = m.now
        override fun epochMs() = m.now
    }
    private val log = SyncLog()
    private val port = FakeLivePort()
    private val live = LiveSender(port, m.c, m.settings, time, log).also { it.start() }
    private fun seqs() = port.sent.map { (LiveStatusCodec.decode(it) as LiveStatusCodec.Decoded.Ok).status.seq }
    private fun tick(ms: Long) { m.advance(ms); live.poll() }

    @Test fun noLeaseNoStatus() {
        m.c.onButton()
        tick(1000)
        assertTrue(port.sent.isEmpty())
    }

    @Test fun leaseOpenStartsTheStreamWithTenSecondCadence() {
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        assertEquals(listOf(1L), seqs()) // sent at once
        repeat(9) { tick(1000) }
        assertEquals(1, port.sent.size)
        tick(1000) // 10 s after the first
        assertEquals(listOf(1L, 2L), seqs())
    }

    @Test fun leaseKeptBeforeKickoffStreamsAtOnceAtKickoff() {
        port.message(WatchContract.LIVE_OPEN)
        assertTrue(port.sent.isEmpty()) // PreMatch
        m.c.onButton()
        live.poll()
        assertEquals(1, port.sent.size)
    }

    @Test fun immediateEventSendsAtOnce() {
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        tick(1000)
        m.c.onGoal(true)
        assertEquals(2L, live.poll())
        assertEquals(1, (LiveStatusCodec.decode(port.sent.last()) as LiveStatusCodec.Decoded.Ok).status.home)
    }

    @Test fun leaseExpiresAfterThirtySeconds() {
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        repeat(29) { tick(1000) }
        val n = port.sent.size
        assertEquals(3, n) // 0, 10, 20 s
        tick(1000) // 30 s: lease gone
        repeat(20) { tick(1000) }
        assertEquals(n, port.sent.size)
        port.message(WatchContract.LIVE_OPEN) // keepalive after expiry: a new lease, sends at once
        assertEquals(n + 1, port.sent.size)
    }

    @Test fun keepaliveExtendsTheLease() {
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        repeat(3) { repeat(10) { tick(1000) }; port.message(WatchContract.LIVE_OPEN) }
        repeat(10) { tick(1000) }
        assertEquals(5, port.sent.size) // 0, 10, 20, 30, 40 s
    }

    @Test fun closeStopsTheStream() {
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        port.message(WatchContract.LIVE_CLOSE)
        repeat(15) { tick(1000) }
        m.c.onGoal(true)
        assertNull(live.poll())
        assertEquals(1, port.sent.size)
    }

    @Test fun failedSendIsDroppedWithNoRetry() {
        port.sendOk = false
        m.c.onButton()
        port.message(WatchContract.LIVE_OPEN)
        repeat(9) { tick(1000) }
        assertEquals(1, port.sent.size) // no re-send of the failed status
        port.sendOk = true
        tick(1000)
        assertEquals(listOf(1L, 2L), seqs()) // the next due status carries the next seq
    }

    @Test fun unknownPathIgnoredAndCloseRemovesTheListener() {
        m.c.onButton()
        port.message("/futbol/live/other")
        assertTrue(port.sent.isEmpty())
        assertTrue(log.lines.any { it.startsWith("W LiveSender: live message ignored") })
        live.close()
        assertEquals(1, port.removed)
        assertNull(port.listener)
    }
}
