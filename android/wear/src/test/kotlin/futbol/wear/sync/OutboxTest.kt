package futbol.wear.sync

import futbol.core.Logger
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.util.Random
import java.util.UUID

/**
 * Requirements 7.4, 9.4 (phase 5 plan §1 row 5.10, §6 "5.10/5.11"): every state transition,
 * held never sent or counted, idempotent writes per Match id, delete only on ack, atomic writes,
 * corrupt and partial files.
 */
class OutboxTest {
    @get:Rule val tmp = TemporaryFolder()

    private class ListLog : Logger {
        val lines = mutableListOf<String>()
        override fun e(tag: String, msg: String) { lines += "E $tag: $msg" }
        override fun w(tag: String, msg: String) { lines += "W $tag: $msg" }
        override fun i(tag: String, msg: String) { lines += "I $tag: $msg" }
        override fun d(tag: String, msg: String) { lines += "D $tag: $msg" }
    }

    private val log = ListLog()
    private val dir by lazy { File(tmp.root, Outbox.DIR) }
    private fun outbox(beforeRename: (File) -> Unit = {}) = Outbox(dir, log, beforeRename)
    private fun id(n: Int) = UUID.nameUUIDFromBytes("m$n".toByteArray()).toString()
    private fun rec(s: String) = """{"m":"$s"}""".toByteArray()

    @Test
    fun pendingIsSentCountedAndDeletedOnlyByAck() {
        val o = outbox()
        assertTrue(o.write(id(1), rec("a"), OutboxState.PENDING))
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        assertEquals(listOf(id(1)), o.toSend())
        assertEquals(1, o.unsyncedCount())
        assertTrue(o.markSent(id(1)))
        assertEquals(OutboxState.SENT, o.state(id(1)))
        assertTrue(o.markSent(id(1)))
        // Lost ack: a sent record is still re-sent and counted.
        assertEquals(listOf(id(1)), o.toSend())
        assertEquals(1, o.unsyncedCount())
        assertTrue(o.ack(id(1)))
        assertNull(o.state(id(1)))
        assertEquals(0, o.unsyncedCount())
        assertTrue(dir.listFiles()!!.isEmpty())
        assertFalse(o.ack(id(1)))
    }

    @Test
    fun heldIsNeverSentOrCountedAndIsPromotedOnSave() {
        val o = outbox()
        assertTrue(o.write(id(1), rec("a"), OutboxState.HELD))
        assertEquals(OutboxState.HELD, o.state(id(1)))
        assertTrue(o.toSend().isEmpty())
        assertEquals(0, o.unsyncedCount())
        assertEquals(listOf(id(1)), o.held())
        assertFalse(o.markSent(id(1)))
        assertFalse(o.markRejected(id(1)))
        assertFalse(o.ack(id(1)))
        assertEquals(OutboxState.HELD, o.state(id(1)))
        assertTrue(o.promote(id(1)))
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        assertEquals(1, o.unsyncedCount())
        assertTrue(o.promote(id(1)))
        assertFalse(o.promote(id(2)))
    }

    @Test
    fun saveAsPendingWriteOverHeldPromotes() {
        val o = outbox()
        o.write(id(1), rec("held"), OutboxState.HELD)
        assertTrue(o.write(id(1), rec("saved"), OutboxState.PENDING))
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        assertArrayEquals(rec("saved"), o.read(id(1)))
    }

    @Test
    fun discardDeletesHeldOnly() {
        val o = outbox()
        o.write(id(1), rec("a"), OutboxState.HELD)
        o.write(id(2), rec("b"), OutboxState.PENDING)
        assertTrue(o.deleteHeld(id(1)))
        assertNull(o.state(id(1)))
        assertNull(o.read(id(1)))
        assertTrue(o.deleteHeld(id(1)))
        assertTrue(o.deleteHeld(id(2)))
        assertEquals(OutboxState.PENDING, o.state(id(2)))
    }

    @Test
    fun rejectedIsKeptNeverResentNorCountedAndAckRemovesIt() {
        val o = outbox()
        o.write(id(1), rec("a"), OutboxState.PENDING)
        o.markSent(id(1))
        assertTrue(o.markRejected(id(1)))
        assertEquals(OutboxState.REJECTED, o.state(id(1)))
        assertTrue(o.toSend().isEmpty())
        assertEquals(0, o.unsyncedCount())
        assertFalse(o.markSent(id(1)))
        assertFalse(o.markRejected(id(2)))
        assertTrue(o.ack(id(1)))
        assertNull(o.state(id(1)))
    }

    @Test
    fun writeIsIdempotentPerMatchId() {
        val o = outbox()
        assertTrue(o.write(id(1), rec("a"), OutboxState.PENDING))
        assertTrue(o.write(id(1), rec("b"), OutboxState.PENDING))
        assertArrayEquals(rec("b"), o.read(id(1)))
        assertEquals(1, o.list().size)
        // A recovery after a crash between Save and the journal clear writes held: never demotes.
        assertTrue(o.write(id(1), rec("c"), OutboxState.HELD))
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        // Once sent or rejected, a write is a no-op that succeeds.
        o.markSent(id(1))
        assertTrue(o.write(id(1), rec("d"), OutboxState.PENDING))
        assertEquals(OutboxState.SENT, o.state(id(1)))
        assertArrayEquals(rec("c"), o.read(id(1)))
        o.markRejected(id(1))
        assertTrue(o.write(id(1), rec("e"), OutboxState.HELD))
        assertEquals(OutboxState.REJECTED, o.state(id(1)))
    }

    @Test
    fun stateSurvivesANewInstance() {
        outbox().apply {
            write(id(1), rec("a"), OutboxState.HELD)
            write(id(2), rec("b"), OutboxState.PENDING); markSent(id(2))
            write(id(3), rec("c"), OutboxState.PENDING); markRejected(id(3))
        }
        val o = outbox()
        assertEquals(listOf(OutboxState.HELD, OutboxState.SENT, OutboxState.REJECTED),
            listOf(1, 2, 3).map { o.state(id(it)) })
        assertEquals(1, o.unsyncedCount())
    }

    @Test
    fun invalidIdsAreRefused() {
        val o = outbox()
        for (bad in listOf("", "../x", "not-a-uuid", id(1).uppercase(), id(1) + "/")) {
            assertFalse(bad, o.write(bad, rec("a"), OutboxState.PENDING))
            assertNull(o.state(bad))
            assertFalse(o.ack(bad))
        }
        assertTrue(o.list().isEmpty())
    }

    @Test
    fun crashBeforeRenameKeepsTheOldRecordAndFailsTheWrite() {
        outbox().write(id(1), rec("old"), OutboxState.HELD)
        val crashing = outbox { throw IOException("killed") }
        assertFalse(crashing.write(id(1), rec("new"), OutboxState.PENDING))
        assertTrue(log.lines.any { it.startsWith("E Outbox: write failed") })
        val o = outbox()
        assertArrayEquals(rec("old"), o.read(id(1)))
        assertEquals(OutboxState.HELD, o.state(id(1)))
        // The torn temp file is not a record and cleanUp removes it.
        assertTrue(File(dir, id(1) + ".json.tmp").exists())
        assertEquals(1, o.list().size)
        o.cleanUp()
        assertFalse(File(dir, id(1) + ".json.tmp").exists())
        assertArrayEquals(rec("old"), o.read(id(1)))
    }

    @Test
    fun crashBetweenRecordAndStateOfANewRecordCountsAsPending() {
        var n = 0
        val crashing = outbox { if (++n == 2) throw IOException("killed") }
        assertFalse(crashing.write(id(1), rec("a"), OutboxState.HELD))
        val o = outbox()
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        assertEquals(1, o.unsyncedCount())
        assertEquals(1, log.lines.count { it.startsWith("W Outbox: state") })
        o.unsyncedCount()
        assertEquals(1, log.lines.count { it.startsWith("W Outbox: state") })
    }

    @Test
    fun stateWriteFailureFailsTheTransitionAndKeepsTheOldState() {
        outbox().write(id(1), rec("a"), OutboxState.HELD)
        val crashing = outbox { throw IOException("disk") }
        assertFalse(crashing.promote(id(1)))
        assertEquals(OutboxState.HELD, outbox().state(id(1)))
    }

    @Test
    fun corruptAndStrayFilesAreHandled() {
        val o = outbox()
        o.write(id(1), rec("a"), OutboxState.PENDING)
        File(dir, id(1) + ".state").writeText("garbage")
        File(dir, id(2) + ".state").writeText("pending")
        File(dir, "notes.json").writeText("{}")
        File(dir, id(3) + ".state.tmp").writeText("x")
        File(dir, id(4) + ".json").writeText("{")
        File(dir, id(4) + ".state").writeText("sent\n")
        assertEquals(OutboxState.PENDING, o.state(id(1)))
        assertNull(o.state(id(2)))
        assertEquals(OutboxState.SENT, o.state(id(4)))
        assertEquals(listOf(id(1), id(4)).sorted(), o.toSend())
        assertEquals(2, o.unsyncedCount())
        o.cleanUp()
        assertFalse(File(dir, id(2) + ".state").exists())
        assertFalse(File(dir, id(3) + ".state.tmp").exists())
        assertTrue(File(dir, "notes.json").exists())
    }

    @Test
    fun deletedDirectoryIsAnEmptyOutboxAndAWriteFailsWhenItCannotBeCreated() {
        assertEquals(0, outbox().unsyncedCount())
        assertTrue(outbox().list().isEmpty())
        dir.parentFile!!.mkdirs()
        dir.writeText("a file where the folder should be")
        assertFalse(outbox().write(id(1), rec("a"), OutboxState.PENDING))
        assertEquals(0, outbox().unsyncedCount())
    }

    /** Random sequences of operations: the count is always the pending + sent records of a model. */
    @Test
    fun countMatchesAModelOverRandomOperations() {
        val rnd = Random(510)
        repeat(30) { round ->
            val d = File(tmp.root, "r$round")
            val o = Outbox(d, log)
            val model = mutableMapOf<String, OutboxState>()
            repeat(60) {
                val k = id(rnd.nextInt(5))
                when (rnd.nextInt(7)) {
                    0 -> { o.write(k, rec("x"), OutboxState.HELD)
                        if (model[k] == null) model[k] = OutboxState.HELD }
                    1 -> { o.write(k, rec("x"), OutboxState.PENDING)
                        if (model[k] == null || model[k] == OutboxState.HELD) model[k] = OutboxState.PENDING }
                    2 -> if (o.promote(k) && model[k] == OutboxState.HELD) model[k] = OutboxState.PENDING
                    3 -> if (o.deleteHeld(k) && model[k] == OutboxState.HELD) model.remove(k)
                    4 -> if (o.markSent(k)) model[k] = OutboxState.SENT
                    5 -> if (o.markRejected(k)) model[k] = OutboxState.REJECTED
                    else -> if (o.ack(k)) model.remove(k)
                }
                assertEquals(model.toSortedMap().toList(), Outbox(d, log).list())
                assertEquals(model.values.count { it == OutboxState.PENDING || it == OutboxState.SENT }, o.unsyncedCount())
            }
        }
    }
}
