package futbol.wear.sync

import futbol.wear.sync.OutboxMessageHandler.Result
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Requirements 9.2, 9.4 (phase 5 plan §6 "5.10/5.11"): ack deletes the record and the data item
 * only for a valid known id, reject marks `rejected` (never re-sent), malformed path or payload is
 * ignored with a W log, `futbol_phone` capability triggers a re-send.
 */
class OutboxListenerServiceTest {
    @get:Rule val tmp = TemporaryFolder()
    private val rig by lazy { SyncRig(tmp.root) }

    @Test
    fun ackDeletesRecordAndDataItem() {
        val id = rig.add(1, OutboxState.SENT)
        assertEquals(Result.ACKED, rig.handler.onMessage("/futbol/ack/$id", "stored".toByteArray()))
        assertNull(rig.outbox.state(id))
        assertEquals(listOf("/futbol/match/$id"), rig.port.deletes)
        assertEquals(0, rig.outbox.unsyncedCount())
    }

    @Test
    fun rejectMarksRejectedKeepsRecordAndIsNeverResent() {
        val id = rig.add(1, OutboxState.SENT)
        assertEquals(Result.REJECTED, rig.handler.onMessage("/futbol/reject/$id", "periodsOrder".toByteArray()))
        assertEquals(OutboxState.REJECTED, rig.outbox.state(id))
        assertTrue(rig.port.deletes.isEmpty())
        assertEquals(0, rig.outbox.unsyncedCount())
        rig.handler.onCapabilityChanged(SyncContract.CAPABILITY_PHONE, 1)
        assertTrue(rig.port.puts.isEmpty())
    }

    @Test
    fun invalidMessagesAreIgnoredWithAWarningAndChangeNothing() {
        val id = rig.add(1, OutboxState.SENT)
        val held = rig.add(2, OutboxState.HELD)
        val unknown = rig.id(9)
        val cases = listOf(
            "/futbol/other/$id" to ByteArray(0),
            "/futbol/ack" to ByteArray(0),
            "/futbol/ack/" to ByteArray(0),
            "/futbol/ack/${id.uppercase()}" to ByteArray(0),
            "/futbol/ack/$id/x" to ByteArray(0),
            "/futbol/ack/../$id" to ByteArray(0),
            "/futbol/ack/$unknown" to ByteArray(0),
            "/futbol/ack/$held" to ByteArray(0),
            "/futbol/reject/$held" to "x".toByteArray(),
            "/futbol/ack/$id" to ByteArray(SyncContract.MAX_PAYLOAD_BYTES + 1),
            "/futbol/reject/$id" to "r".repeat(SyncContract.MAX_REASON_CHARS + 1).toByteArray(),
            "/futbol/reject/$id" to byteArrayOf(0xC3.toByte(), 0x28),
        )
        for ((path, payload) in cases) {
            val before = rig.log.lines.size
            assertEquals(path, Result.IGNORED, rig.handler.onMessage(path, payload))
            assertTrue(path, rig.log.lines.drop(before).any { it.startsWith("W OutboxListener") })
        }
        assertEquals(OutboxState.SENT, rig.outbox.state(id))
        assertEquals(OutboxState.HELD, rig.outbox.state(held))
        assertTrue(rig.port.deletes.isEmpty())
    }

    @Test
    fun nullPayloadAckIsAccepted() {
        val id = rig.add(1, OutboxState.PENDING)
        assertEquals(Result.ACKED, rig.handler.onMessage("/futbol/ack/$id", null))
    }

    @Test
    fun capabilityChangeResendsOnlyWhenFutbolPhoneIsReachable() {
        val id = rig.add(1, OutboxState.SENT)
        assertEquals(0, rig.handler.onCapabilityChanged(SyncContract.CAPABILITY_PHONE, 0))
        assertEquals(0, rig.handler.onCapabilityChanged("futbol_watch", 1))
        assertTrue(rig.port.puts.isEmpty())
        assertEquals(1, rig.handler.onCapabilityChanged(SyncContract.CAPABILITY_PHONE, 2))
        assertEquals(listOf("/futbol/match/$id"), rig.port.puts.map { it.path })
    }
}
