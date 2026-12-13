package futbol.phone.sync
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.record.MatchRecordCodec
import futbol.phone.AndroidLogger
import futbol.phone.health.HealthMapper
import futbol.phone.store.FileStoreIo
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import java.io.File
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
/**
 * Phone step of the paired-emulator sync end to end (task 6.7, design "Sync end to end"): the
 * Match the watch synced (id from the host, `-e futbolMatchId <id>`) is in the app's own store
 * (`files/matches/`), passes the Core validator, its Health Connect state is `written`, and its
 * exercise session is readable from Health Connect by client record id. Skipped without the
 * argument, so the connected run of selection `phone` does not depend on a synced Match.
 * Result lines: `E2E RESULT key=value` (ids, counts and states only).
 */
@RunWith(AndroidJUnit4::class)
class SyncedRecordCheckTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val context = inst.targetContext
    @Test
    fun synced_match_is_stored_and_in_health_connect() = runBlocking<Unit> {
        val id = InstrumentationRegistry.getArguments().getString("futbolMatchId")
        assumeTrue("host-driven only (-e futbolMatchId <id>)", id != null)
        val store = MatchStore(FileStoreIo(File(context.filesDir, MatchStore.DIR)), AndroidLogger)
        assertTrue("$id not in the phone store", store.has(id!!))
        val bytes = store.getBytes(id)
        assertNotNull("$id unreadable", bytes)
        val d = MatchRecordCodec.decode(bytes!!)
        assertTrue("stored record fails validation: $d", d is MatchRecordCodec.Decoded.Ok)
        val record = (d as MatchRecordCodec.Decoded.Ok).record
        assertEquals("wear", record.app)
        result("stored", "${bytes.size} B periods=${record.periods.size}")
        val state = store.healthState(id)
        result("health_state", state.toString())
        assertEquals("Health Connect state", HealthState.WRITTEN, state)
        val cid = HealthMapper.clientRecordId(id, HealthMapper.KIND_SESSION, 0)
        val from = Instant.ofEpochMilli(record.startEpochMs).minus(Duration.ofMinutes(5))
        val to = Instant.ofEpochMilli(record.endEpochMs).plus(Duration.ofMinutes(5))
        val sessions = HealthConnectClient.getOrCreate(context)
            .readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(from, to))).records
            .filter { it.metadata.dataOrigin.packageName == context.packageName && it.metadata.clientRecordId == cid }
        result("hc_sessions", sessions.size.toString())
        assertEquals("exercise sessions with client record id $cid", 1, sessions.size)
        assertEquals(ExerciseSessionRecord.EXERCISE_TYPE_SOCCER, sessions.single().exerciseType)
    }
    private fun result(key: String, value: String) { Log.i(TAG, "E2E RESULT $key=$value") }
    private companion object { const val TAG = "FutbolE2e" }
}
