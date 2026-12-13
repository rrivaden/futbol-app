package futbol.wear.health
import android.Manifest
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.ExerciseEndReason
import futbol.core.FieldSpec
import futbol.core.Logger
import futbol.core.TimeSource
import futbol.wear.GateCache
import futbol.wear.perm.Granted
import futbol.wear.perm.READ_HEART_RATE
import futbol.wear.recovery.MatchIds
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File
import java.io.IOException
import java.util.UUID
/**
 * Requirements 7.1, 7.2, 7.4, 7.5, 4.9 (design `HsRecorder` row; phase 5 plan §3 RecorderPort
 * row, findings 1, 5, 7, 8): create from the gate cache, start/resume failure → lost, own end
 * ignored, platform end → lost with a `held` copy, Save after lost or a recovered STOPPED,
 * outbox write failure then retry, end failure after the outbox write.
 */
@RunWith(RobolectricTestRunner::class)
class HsRecorderTest {
    @get:Rule val tmp = TemporaryFolder()
    private class ListLog : Logger {
        val lines = mutableListOf<String>()
        override fun e(tag: String, msg: String) { lines += "E $tag: $msg" }
        override fun w(tag: String, msg: String) { lines += "W $tag: $msg" }
        override fun i(tag: String, msg: String) { lines += "I $tag: $msg" }
        override fun d(tag: String, msg: String) { lines += "D $tag: $msg" }
    }
    private class Clock : TimeSource {
        var now = 1_000L
        var epoch = 1_765_500_000_000L
        override fun nowMs() = now
        override fun epochMs() = epoch
    }
    /** The record source a Core controller provides; the bytes carry the end reason. */
    private class Source : RecordSource {
        var kickoff: Long? = 1_765_500_000_000L
        var reason = "STOPPED"
        var builds = 0
        override fun kickoffEpochMs() = kickoff
        override fun record(id: String): ByteArray { builds++; return """{"id":"$id","endReason":"$reason"}""".toByteArray() }
    }
    private val log = ListLog()
    private val gw = FakeGateway()
    private val clock = Clock()
    private val src = Source()
    private val soccer = setOf<DataType<*, *>>(
        DataType.HEART_RATE_BPM, DataType.HEART_RATE_BPM_STATS, DataType.LOCATION,
        DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL, DataType.STEPS_TOTAL,
    )
    private val all = Granted(36, setOf(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
    private val cache = GateCache().apply { supported = soccer; granted = all }
    private var lost = 0
    private var failRenames = 0
    private val dir by lazy { File(tmp.root, Outbox.DIR) }
    private val outbox by lazy {
        Outbox(dir, log) { if (failRenames > 0) { failRenames--; throw IOException("disk full") } }
    }
    private val id get() = MatchIds.fromKickoff(src.kickoff!!)
    private fun recorder(bind: Boolean = true) = HsRecorder(gw, cache, outbox, clock, log) { it() }.also {
        if (bind) it.bind(src) { lost++; src.reason = "LOST" }
    }
    private fun started(): HsRecorder = recorder().also { assertTrue(it.create(spec())); it.start() }
    private fun spec() = FieldSpec(scoreFields = true, knockoutFields = false)
    private fun text(i: String) = outbox.read(i)?.toString(Charsets.UTF_8)
    // ---- create ----------------------------------------------------------------------------
    @Test
    fun createUsesTheGateCacheAndGpsOnlyWithFineLocation() {
        val r = recorder()
        assertTrue(r.create(spec()))
        assertEquals(soccer - DataType.STEPS_TOTAL, gw.configured!!.first)
        assertTrue(gw.configured!!.second)
        cache.granted = Granted(36, setOf(READ_HEART_RATE, Manifest.permission.ACCESS_COARSE_LOCATION))
        assertTrue(r.create(spec()))
        assertEquals(setOf<DataType<*, *>>(DataType.HEART_RATE_BPM, DataType.HEART_RATE_BPM_STATS), gw.configured!!.first)
        assertFalse(gw.configured!!.second)
    }
    @Test
    fun createFailsWithoutGateCapabilitiesOnApiErrorOrUnbound() {
        cache.supported = null
        assertFalse(recorder().create(spec()))
        assertTrue(log.lines.any { it.startsWith("W HsRecorder: no capabilities") })
        cache.supported = soccer
        gw.configureError = IllegalArgumentException("bad config")
        assertFalse(recorder().create(spec()))
        gw.configureError = null
        assertFalse(recorder(bind = false).create(spec()))
        cache.granted = Granted(36, setOf(Manifest.permission.ACCESS_COARSE_LOCATION))
        assertFalse(recorder().create(spec())) // empty data types after the gate: defect, E
        assertTrue(log.lines.any { it.startsWith("E HsRecorder: empty data-type set") })
        assertTrue(gw.calls.isEmpty())
    }
    // ---- start / resume / stop / lap -------------------------------------------------------
    @Test
    fun firstStartStartsLaterStartResumes() {
        val r = started()
        assertTrue(r.isRecording())
        assertEquals(1_000L, r.startedAtMs)
        r.addLap(); r.stop()
        assertFalse(r.isRecording())
        clock.now = 61_000L
        r.start()
        assertTrue(r.isRecording())
        assertEquals(1_000L, r.startedAtMs) // elapsed counts from the first start
        assertEquals(listOf("start", "lap", "pause", "resume"), gw.calls)
        assertEquals(0, lost)
    }
    @Test
    fun startFutureFailureIsLost() {
        gw.autoOk = false
        val r = recorder().also { it.create(spec()); it.start() }
        gw.complete("start", IllegalStateException("denied"))
        assertEquals(1, lost)
        assertFalse(r.isRecording())
        assertTrue(log.lines.any { it.startsWith("W HsRecorder: start failed") })
        assertEquals(OutboxState.HELD, outbox.state(id))
        assertTrue(text(id)!!.contains("LOST"))
    }
    @Test
    fun resumeFutureFailureIsLost() {
        gw.autoOk = false
        val r = recorder().also { it.create(spec()); it.start() }
        gw.complete("start")
        r.stop(); gw.complete("pause")
        r.start()
        gw.complete("resume", RuntimeException("gone"))
        assertEquals(1, lost)
        assertTrue(log.lines.any { it.startsWith("W HsRecorder: resume failed") })
        r.start() // Resume after lost does nothing (the Core rejects it anyway)
        assertEquals(listOf("start", "pause", "resume"), gw.calls)
    }
    // ---- exercise-ended callback -----------------------------------------------------------
    @Test
    fun ownEndIsIgnoredAlsoWhenItArrivesInTheNextMatch() {
        val r = started()
        r.stop()
        assertTrue(r.save())
        assertEquals("end", gw.calls.last())
        assertTrue(r.create(spec())); r.start() // next Match before the end callback arrived
        gw.platformEnds(ExerciseEndReason.USER_END)
        assertEquals(0, lost)
        assertTrue(r.isRecording())
        gw.platformEnds(ExerciseEndReason.AUTO_END_PERMISSION_LOST) // a real loss is still seen
        assertEquals(1, lost)
    }
    @Test
    fun permissionLostEndIsLostWithHeldCopyThenSaveWorks() {
        val r = started()
        gw.platformEnds(ExerciseEndReason.AUTO_END_PERMISSION_LOST)
        assertEquals(1, lost)
        assertTrue(log.lines.any { it == "W HsRecorder: exercise ended by the platform, reason ${ExerciseEndReason.AUTO_END_PERMISSION_LOST} (AUTO_END_PERMISSION_LOST)" })
        assertEquals(OutboxState.HELD, outbox.state(id))
        assertEquals(0, outbox.unsyncedCount()) // nothing queued until the user chooses
        gw.platformEnds(ExerciseEndReason.AUTO_END_PERMISSION_LOST) // repeat: no second loss
        assertEquals(1, lost)
        // Save after LOST: pending, same id, no end call (no exercise left).
        assertTrue(r.save())
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertEquals(listOf("start"), gw.calls)
        assertEquals(1, outbox.list().size)
    }
    @Test
    fun pauseExpiryInSummaryIsLostAndSaveStillWorks() {
        val r = started()
        r.stop() // Summary
        gw.platformEnds(ExerciseEndReason.AUTO_END_PAUSE_EXPIRED)
        assertEquals(1, lost)
        assertTrue(r.save())
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertEquals(listOf("start", "pause"), gw.calls)
    }
    @Test
    fun discardAfterLostDeletesTheHeldCopy() {
        val r = started()
        gw.platformEnds(ExerciseEndReason.AUTO_END_PERMISSION_LOST)
        assertEquals(OutboxState.HELD, outbox.state(id))
        assertTrue(r.discard())
        assertNull(outbox.state(id))
        assertEquals(listOf("start"), gw.calls)
    }
    @Test
    fun discardEndsTheOwnedExercise() {
        val r = started()
        assertTrue(r.discard())
        assertEquals(listOf("start", "end"), gw.calls)
        assertTrue(outbox.list().isEmpty())
        gw.platformEnds(ExerciseEndReason.USER_END)
        assertEquals(0, lost)
    }
    // ---- save ------------------------------------------------------------------------------
    @Test
    fun saveWritesPendingBeforeEndingTheExercise() {
        val r = started()
        r.stop()
        gw.autoOk = false
        assertTrue(r.save())
        assertEquals(OutboxState.PENDING, outbox.state(id)) // written before the end completes
        assertEquals(listOf("start", "pause", "end"), gw.calls)
        assertFalse(r.isRecording())
    }
    @Test
    fun saveAfterRecoveredStoppedPromotesHeld() {
        // Recovery wrote the record as held and the controller restored the Match; no exercise.
        assertTrue(outbox.write(id, src.record(id), OutboxState.HELD))
        val r = recorder()
        assertTrue(r.save())
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertTrue(gw.calls.isEmpty())
    }
    @Test
    fun outboxWriteFailureThenRetryHasOneRecordWithTheSameId() {
        val r = started()
        r.stop()
        failRenames = 1
        assertFalse(r.save()) // Save failed: stays in the Save menu
        assertEquals(listOf("start", "pause"), gw.calls) // exercise not ended
        assertTrue(r.save()) // Save again repeats the step
        assertEquals(listOf(id), outbox.list().map { it.first })
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertEquals(1, gw.calls.count { it == "end" })
        assertTrue(r.save()) // a third Save is idempotent per id, no second end
        assertEquals(1, outbox.list().size)
        assertEquals(1, gw.calls.count { it == "end" })
    }
    @Test
    fun endFailureAfterOutboxWrittenIsStillSaved() {
        val r = started()
        gw.autoOk = false
        assertTrue(r.save())
        gw.complete("end", IllegalStateException("binder died"))
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertTrue(log.lines.any { it.startsWith("W HsRecorder: end exercise failed") })
        assertEquals(0, lost)
        // No ended callback will come for the failed end, so a later platform end is a real loss.
        assertTrue(r.create(spec())); r.start(); gw.complete("start")
        gw.platformEnds(ExerciseEndReason.AUTO_END_PERMISSION_LOST)
        assertEquals(1, lost)
    }
    @Test
    fun matchIdFallsBackToTheFirstStartEpoch() {
        src.kickoff = null
        val r = started()
        assertEquals(MatchIds.fromKickoff(clock.epoch), r.matchId())
        assertTrue(r.save())
        assertArrayEquals(src.record(MatchIds.fromKickoff(clock.epoch)), outbox.read(MatchIds.fromKickoff(clock.epoch)))
    }
    @Test
    fun matchIdsAreStableVersion5Uuids() {
        val a = MatchIds.fromKickoff(1_765_500_000_000L)
        assertEquals(a, MatchIds.fromKickoff(1_765_500_000_000L))
        assertFalse(a == MatchIds.fromKickoff(1_765_500_000_001L))
        assertEquals(5, UUID.fromString(a).version())
        assertTrue(Outbox.isValidId(a))
    }
}
