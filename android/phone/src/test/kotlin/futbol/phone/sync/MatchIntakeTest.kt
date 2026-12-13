package futbol.phone.sync

import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import futbol.phone.PhoneSyncContract
import futbol.phone.TestLogger
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Task 6.2, plan D4: the intake of /futbol/match/<id> through MatchSyncProcessor with fake ports
// and the in-memory store (Requirements 9.2, 9.5).
class MatchIntakeTest {
    private val regulation = Fixtures.matchRecord("valid-regulation")
    private val id = "5e1d0c4a-0000-4000-8000-000000000001"
    private val path = PhoneSyncContract.matchPath(id)
    private val log = TestLogger()
    private val rig = SyncRig()
    private val store = MatchStore(rig.io, log)
    private val processor = MatchSyncProcessor(MatchIntake(store, log), rig.messages, rig.data, { rig.queue }, InlineMainRunner, log)

    private fun rejectReason(): String {
        assertEquals(1, rig.sent.size)
        assertEquals(PhoneSyncContract.rejectPath(id), rig.sent[0].second)
        return rig.sent[0].third.toString(Charsets.UTF_8)
    }

    private fun assertRejected(reason: String) {
        assertEquals(reason, rejectReason())
        assertEquals(1, rig.deleted.size)
        assertFalse(store.has(id))
        assertTrue(rig.enqueued.isEmpty())
    }

    private fun assertNothingSent() {
        assertTrue(rig.sent.isEmpty())
        assertTrue(rig.deleted.isEmpty())
        assertTrue(rig.enqueued.isEmpty())
    }

    @Test
    fun validRecordIsStoredWithPendingNewBeforeTheAck() {
        processor.process(FakeMatchItem(path, regulation))
        assertArrayEquals(regulation, store.getBytes(id))
        assertEquals(HealthState.PENDING_NEW, store.healthState(id))
        assertEquals(
            listOf("write $id.json", "write $id.health", "send ${PhoneSyncContract.ackPath(id)}", "delete", "enqueue"),
            rig.events,
        )
        assertEquals("watch-node", rig.sent.single().first)
        assertEquals(0, rig.sent.single().third.size)
        assertEquals(listOf("wear://watch-node$path"), rig.deleted)
        assertEquals(listOf(id), rig.enqueued)
    }

    @Test
    fun duplicateIsAckedAgainWithNoSecondWriteAndNoEnqueue() {
        processor.process(FakeMatchItem(path, regulation))
        rig.events.clear(); rig.sent.clear(); rig.deleted.clear(); rig.enqueued.clear()
        val again = FakeMatchItem(path, regulation)
        processor.process(again)
        assertEquals(listOf("send ${PhoneSyncContract.ackPath(id)}", "delete"), rig.events)
        assertTrue(rig.enqueued.isEmpty())
    }

    @Test
    fun duplicateOfSyncedRecordWithNoHealthFileWritesPendingNew() {
        store.put(id, regulation)
        rig.events.clear()
        processor.process(FakeMatchItem(path, null)) // even with no asset, the stored record is acked
        assertEquals(HealthState.PENDING_NEW, store.healthState(id))
        assertEquals(listOf("write $id.health", "send ${PhoneSyncContract.ackPath(id)}", "delete"), rig.events)
        assertTrue(rig.enqueued.isEmpty())
    }

    @Test
    fun duplicateKeepsAnExistingHealthState() {
        store.put(id, regulation)
        store.setHealthState(id, HealthState.WRITTEN)
        processor.process(FakeMatchItem(path, regulation))
        assertEquals(HealthState.WRITTEN, store.healthState(id))
    }

    @Test
    fun storeFailureOnTheStateWriteGivesNoAck() {
        rig.io.failOn = ".health"
        processor.process(FakeMatchItem(path, regulation))
        assertNothingSent()
        assertTrue(log.lines.any { it.startsWith("E/") && it.endsWith("IOException") })
    }

    @Test
    fun storeFailureOnTheRecordWriteGivesNoAck() {
        rig.io.failOn = ".json"
        processor.process(FakeMatchItem(path, regulation))
        assertNothingSent()
        assertFalse(store.has(id))
    }

    @Test
    fun sha256Mismatch() {
        processor.process(FakeMatchItem(path, regulation, sha256 = "00".repeat(32)))
        assertRejected("sha256 mismatch")
    }

    @Test
    fun uppercaseSha256IsAMismatch() {
        processor.process(FakeMatchItem(path, regulation, sha256 = MatchIntake.sha256Hex(regulation).uppercase()))
        assertRejected("sha256 mismatch")
    }

    @Test
    fun sizeMismatch() {
        processor.process(FakeMatchItem(path, regulation, declaredSize = regulation.size - 1))
        assertRejected("size mismatch")
    }

    @Test
    fun missingSizeIsASizeMismatch() {
        processor.process(FakeMatchItem(path, regulation, declaredSize = null))
        assertRejected("size mismatch")
    }

    @Test
    fun declaredOversizeIsRejectedWithoutReading() {
        val item = FakeMatchItem(path, regulation, declaredSize = PhoneSyncContract.MAX_RECORD_BYTES + 1)
        processor.process(item)
        assertRejected("too large")
        assertEquals(0, item.readCount)
    }

    @Test
    fun assetLargerThanTheLimitIsRejected() {
        val big = ByteArray(PhoneSyncContract.MAX_RECORD_BYTES + 10)
        processor.process(FakeMatchItem(path, big, declaredSize = PhoneSyncContract.MAX_RECORD_BYTES))
        assertRejected("too large")
    }

    @Test
    fun missingAsset() {
        processor.process(FakeMatchItem(path, null, declaredSize = 10, sha256 = "x"))
        assertRejected("no asset")
    }

    @Test
    fun assetReadFailureGivesNoAckAndKeepsTheItem() {
        processor.process(FakeMatchItem(path, regulation, failRead = true))
        assertNothingSent()
    }

    @Test
    fun codecRejectionSendsTheRuleName() {
        val bad = Fixtures.matchRecord("invalid-schema")
        val rule = (MatchRecordCodec.decode(bad) as MatchRecordCodec.Decoded.Rejected).rule
        processor.process(FakeMatchItem(path, bad))
        val reason = rejectReason()
        assertEquals(rule, reason)
        assertTrue(reason.length <= PhoneSyncContract.MAX_REASON_CHARS)
        assertFalse(store.has(id))
    }

    @Test
    fun recordIdDifferentFromPathId() {
        val other = "5e1d0c4a-0000-4000-8000-0000000000ff"
        processor.process(FakeMatchItem(PhoneSyncContract.matchPath(other), regulation))
        assertEquals("id mismatch", rig.sent.single().third.toString(Charsets.UTF_8))
        assertEquals(PhoneSyncContract.rejectPath(other), rig.sent.single().second)
        assertFalse(store.has(other))
    }

    @Test
    fun importedGarminRecordIsNotSynced() {
        val imported = Fixtures.matchRecord("valid-imported-fit")
        val importedId = "5e1d0c4a-0000-4000-8000-000000000005"
        processor.process(FakeMatchItem(PhoneSyncContract.matchPath(importedId), imported))
        assertEquals("import not synced", rig.sent.single().third.toString(Charsets.UTF_8))
        assertFalse(store.has(importedId))
        assertTrue(rig.enqueued.isEmpty())
    }

    @Test
    fun badPathIdIsIgnoredAndItsItemDeleted() {
        val item = FakeMatchItem(PhoneSyncContract.MATCH_PREFIX + "../../etc", regulation)
        processor.process(item)
        assertTrue(rig.sent.isEmpty())
        assertEquals(listOf(item.uri), rig.deleted)
        assertEquals(0, item.readCount)
        assertTrue(rig.io.mem.files.isEmpty())
    }

    @Test
    fun otherPathsAreIgnored() {
        processor.process(FakeMatchItem("/futbol/other/$id", regulation))
        assertNothingSent()
        assertNull(store.getBytes(id))
    }
}
