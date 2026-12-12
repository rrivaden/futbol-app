package futbol.wear.sync

import android.content.Context
import futbol.core.Logger
import futbol.core.MatchController
import futbol.wear.hooks.MatchHost
import futbol.wear.hooks.SyncHook
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Requirements 9.2, 9.4, 9.5 (phase 5 plan §1 row 5.11, §6 "5.10/5.11"): send envelope, urgent and
 * `sentAtMs`, pending → sent, re-send on all three triggers incl. lost ack, `held`/`rejected` never
 * sent, empty outbox sends nothing on every trigger.
 */
class DataLayerSyncTest {
    @get:Rule val tmp = TemporaryFolder()
    private val rig by lazy { SyncRig(tmp.root) }

    private fun hook(): SyncHook = SyncHook(FakeHost(rig.log)) { rig.sync }

    /** The three triggers: MatchService start, PreMatch display, `futbol_phone` reachable. */
    private fun triggers(): List<Pair<String, () -> Unit>> {
        val h = hook()
        return listOf(
            "service start" to { h.onServiceStart() },
            "PreMatch shown" to { h.onPreMatchShown() },
            "futbol_phone reachable" to { rig.handler.onCapabilityChanged(SyncContract.CAPABILITY_PHONE, 1); Unit },
        )
    }

    @Test
    fun sendsEnvelopeWithAssetUrgentAndSentAtThenMarksSent() {
        val id = rig.add(1, OutboxState.PENDING)
        assertEquals(1, rig.sync.resendPending())
        val item = rig.port.puts.single()
        assertEquals("/futbol/match/$id", item.path)
        assertArrayEquals(rig.rec(1), item.record)
        assertEquals(rig.rec(1).size, item.size)
        assertEquals(SyncContract.sha256Hex(rig.rec(1)), item.sha256)
        assertEquals(64, item.sha256.length)
        assertTrue(item.urgent)
        assertEquals(rig.time.epoch, item.sentAtMs)
        assertEquals(OutboxState.SENT, rig.outbox.state(id))
    }

    @Test
    fun failedPutStaysPendingAndIsRetried() {
        val id = rig.add(1, OutboxState.PENDING)
        rig.port.putSucceeds = false
        rig.sync.resendPending()
        assertEquals(OutboxState.PENDING, rig.outbox.state(id))
        rig.port.putSucceeds = true
        rig.sync.resendPending()
        assertEquals(2, rig.port.puts.size)
        assertEquals(OutboxState.SENT, rig.outbox.state(id))
    }

    @Test
    fun pendingPutMarksSentOnlyWhenTheTaskCompletes() {
        val id = rig.add(1, OutboxState.PENDING)
        rig.port.autoComplete = false
        rig.sync.resendPending()
        assertEquals(OutboxState.PENDING, rig.outbox.state(id))
        rig.port.complete(true)
        assertEquals(OutboxState.SENT, rig.outbox.state(id))
    }

    @Test
    fun eachTriggerResendsEveryUnackedRecordWithANewSentAt() {
        val p = rig.add(1, OutboxState.PENDING)
        val s = rig.add(2, OutboxState.SENT)
        for ((name, fire) in triggers()) {
            rig.port.puts.clear()
            rig.time.epoch += 1000
            fire()
            assertEquals(name, setOf("/futbol/match/$p", "/futbol/match/$s"), rig.port.puts.map { it.path }.toSet())
            assertTrue(name, rig.port.puts.all { it.sentAtMs == rig.time.epoch && it.urgent })
        }
        assertEquals(OutboxState.SENT, rig.outbox.state(p))
    }

    @Test
    fun sentAtMsChangesTheDataItemOnEveryResend() {
        rig.add(1, OutboxState.PENDING)
        rig.sync.resendPending()
        rig.time.epoch += 1
        rig.sync.resendPending()
        val (a, b) = rig.port.puts
        assertEquals(a.path, b.path)
        assertNotEquals(a.sentAtMs, b.sentAtMs)
    }

    @Test
    fun lostAckIsResentOnTheNextTriggerUntilAcked() {
        val id = rig.add(1, OutboxState.PENDING)
        hook().onServiceStart()
        assertEquals(OutboxState.SENT, rig.outbox.state(id))
        // The phone stored it and deleted the data item, but its ack never arrived.
        for ((name, fire) in triggers()) {
            rig.port.puts.clear()
            fire()
            assertEquals(name, listOf("/futbol/match/$id"), rig.port.puts.map { it.path })
        }
        assertEquals(OutboxMessageHandler.Result.ACKED, rig.handler.onMessage("/futbol/ack/$id", ByteArray(0)))
        rig.port.puts.clear()
        triggers().forEach { it.second() }
        assertTrue(rig.port.puts.isEmpty())
    }

    @Test
    fun heldAndRejectedAreNeverSentOnAnyTrigger() {
        rig.add(1, OutboxState.HELD)
        rig.add(2, OutboxState.REJECTED)
        for ((name, fire) in triggers()) {
            fire()
            assertTrue(name, rig.port.puts.isEmpty())
        }
        assertEquals(OutboxState.HELD, rig.outbox.state(rig.id(1)))
        assertEquals(OutboxState.REJECTED, rig.outbox.state(rig.id(2)))
    }

    @Test
    fun emptyOutboxSendsNothingOnEveryTrigger() {
        for ((name, fire) in triggers()) {
            fire()
            assertTrue(name, rig.port.puts.isEmpty())
        }
        assertEquals(0, rig.sync.resendPending())
    }

    @Test
    fun hookSurvivesADataLayerThatCannotBeCreated() {
        val h = SyncHook(FakeHost(rig.log)) { throw IllegalStateException("no play services") }
        h.onServiceStart()
        h.onPreMatchShown()
        assertTrue(rig.log.lines.any { it.startsWith("W SyncHook") })
    }

    private class FakeHost(override val log: Logger) : MatchHost {
        override val context: Context get() = error("unused")
        override val controller: MatchController get() = error("unused")
        override fun publish() = Unit
        override fun stopIfIdle() = Unit
        override fun setRecovering(on: Boolean) = Unit
    }
}
