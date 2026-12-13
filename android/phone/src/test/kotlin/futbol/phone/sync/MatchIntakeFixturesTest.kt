package futbol.phone.sync
import futbol.core.record.MatchRecord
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
// Task 6.5: every shared Match_Record fixture through the listener intake (MatchSyncProcessor with
// fake ports and the in-memory store). invalid-* is rejected with its `_expectRule` as the reason;
// valid-* synced records are stored, acked and enqueued; the imported one is refused.
class MatchIntakeFixturesTest {
    private val pathId = "5e1d0c4a-0000-4000-8000-000000000001"
    private class Run {
        val log = TestLogger()
        val rig = SyncRig()
        val store = MatchStore(rig.io, log)
        val processor = MatchSyncProcessor(MatchIntake(store, log), rig.messages, rig.data, { rig.queue }, InlineMainRunner, log)
    }
    private fun expectRule(bytes: ByteArray): String =
        Regex("\"_expectRule\"\\s*:\\s*\"([^\"]+)\"").find(bytes.decodeToString())?.groupValues?.get(1)
            ?: error("no _expectRule")
    @Test
    fun everyInvalidFixtureIsRejectedWithItsRule() {
        val files = Fixtures.matchRecordFiles("invalid-")
        assertEquals("invalid fixtures", 39, files.size)
        for (f in files) {
            val bytes = f.readBytes()
            val rule = expectRule(bytes)
            val run = Run()
            run.processor.process(FakeMatchItem(PhoneSyncContract.matchPath(pathId), bytes))
            val sent = run.rig.sent.singleOrNull() ?: error("${f.name}: sent ${run.rig.sent.size} messages")
            assertEquals(f.name, PhoneSyncContract.rejectPath(pathId), sent.second)
            assertEquals(f.name, rule, sent.third.decodeToString())
            assertTrue(f.name, sent.third.size <= PhoneSyncContract.MAX_REASON_CHARS)
            assertEquals(f.name, listOf("wear://watch-node${PhoneSyncContract.matchPath(pathId)}"), run.rig.deleted)
            assertFalse(f.name, run.store.has(pathId))
            assertNull(f.name, run.store.healthState(pathId))
            assertTrue(f.name, run.rig.enqueued.isEmpty())
        }
    }
    @Test
    fun everyValidFixtureIsAckedOrRefusedAsAnImport() {
        val files = Fixtures.matchRecordFiles("valid-")
        assertEquals("valid fixtures", 6, files.size)
        for (f in files) {
            val bytes = f.readBytes()
            val r = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record
            val run = Run()
            run.processor.process(FakeMatchItem(PhoneSyncContract.matchPath(r.id), bytes))
            val sent = run.rig.sent.single()
            if (r.app == MatchRecord.APP_GARMIN) {
                assertEquals(f.name, PhoneSyncContract.rejectPath(r.id), sent.second)
                assertEquals(f.name, "import not synced", sent.third.decodeToString())
                assertFalse(f.name, run.store.has(r.id))
                assertTrue(f.name, run.rig.enqueued.isEmpty())
            } else {
                assertEquals(f.name, PhoneSyncContract.ackPath(r.id), sent.second)
                assertEquals(f.name, 0, sent.third.size)
                assertArrayEquals(f.name, bytes, run.store.getBytes(r.id))
                assertEquals(f.name, HealthState.PENDING_NEW, run.store.healthState(r.id))
                assertEquals(f.name, listOf(r.id), run.rig.enqueued)
            }
            assertEquals(f.name, 1, run.rig.deleted.size)
        }
    }
}
