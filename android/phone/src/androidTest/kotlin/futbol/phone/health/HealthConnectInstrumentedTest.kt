package futbol.phone.health
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.phone.AndroidFixtures
import futbol.phone.AndroidLogger
import futbol.phone.store.FileStoreIo
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import java.io.File
import java.io.FileInputStream
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.reflect.KClass
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
/**
 * Task 6.6 (phase 6 phone plan "6.6", port of spike S8): the shared fixture `valid-regulation`
 * goes through the real [HealthConnectWriter] and [RealHealthPort] into Health Connect on the phone
 * emulator, is read back by client record id (session with laps and route, heart rate, speed,
 * distance, calories) and compared with [HealthMapper.map]; a second write of the same Match
 * upserts (one record per client record id, same Health Connect ids).
 *
 * - Grants: AGP's connectedDebugAndroidTest installs the APKs itself and uninstalls them after
 *   the run, so a host-side `adb shell pm grant` before Gradle would not survive the install. The
 *   test grants the six `WRITE_*` permissions of [HealthPermissions.REQUIRED] as the shell user
 *   (`pm grant`, as S8's run-s8.sh did); no `READ_*` (S8: own records read without them).
 * - Times: the fixture is shifted so it starts 3 hours ago (whole minutes), inside the window
 *   Health Connect reads without the history permission; everything else is the fixture's content.
 * - Logs: `HC66 RESULT key=value` lines (counts and states only, no coordinates, HR or scores).
 */
@RunWith(AndroidJUnit4::class)
class HealthConnectInstrumentedTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val context = inst.targetContext
    private val pkg = context.packageName
    private val client by lazy { HealthConnectClient.getOrCreate(context) }
    private lateinit var dir: File
    private lateinit var store: MatchStore
    private lateinit var record: MatchRecord
    private lateinit var expected: List<Record>
    @Before
    fun setUp() = runBlocking<Unit> {
        assertEquals("Health Connect not available", HealthConnectClient.SDK_AVAILABLE, HealthConnectClient.getSdkStatus(context))
        for (p in HealthPermissions.REQUIRED) {
            val out = shell("pm grant $pkg $p").trim()
            if (out.isNotEmpty()) result("grant", "${p.removePrefix("android.permission.health.")}: $out")
        }
        val missing = HealthPermissions.missing(client.permissionController.getGrantedPermissions())
        result("missing", missing.size.toString())
        assertTrue("not granted: $missing", missing.isEmpty())
        dir = File(context.cacheDir, "hc66-${System.nanoTime()}").apply { mkdirs() }
        store = MatchStore(FileStoreIo(dir), AndroidLogger)
        record = recent(decode(AndroidFixtures.matchRecord("valid-regulation")))
        expected = HealthMapper.map(record)
        deleteOwn()
        store.put(record.id, MatchRecordCodec.encode(record))
        store.setHealthState(record.id, HealthState.PENDING_NEW)
    }
    @After
    fun tearDown() = runBlocking<Unit> {
        runCatching { deleteOwn() }
        dir.deleteRecursively()
    }
    @Test
    fun write_read_back_and_rewrite_without_duplicates() = runBlocking<Unit> {
        val writer = HealthConnectWriter(RealHealthPort(context), store, CoroutineScope(SupervisorJob() + Dispatchers.Default), AndroidLogger)
        val first = writer.write(record.id)
        result("first_write", first.toString())
        assertEquals(HealthState.WRITTEN, first)
        assertEquals(HealthState.WRITTEN, store.healthState(record.id))
        val read1 = readAll()
        assertMatchesExpected(read1)
        // A later owed write of the same Match (re-intake before the ack, or Retry): same ids, same version.
        store.setHealthState(record.id, HealthState.PENDING_NEW)
        val second = writer.write(record.id)
        result("second_write", second.toString())
        assertEquals(HealthState.WRITTEN, second)
        val read2 = readAll()
        assertMatchesExpected(read2)
        for (type in TYPES) {
            val before = read1.getValue(type).associate { it.metadata.clientRecordId to it.metadata.id }
            val after = read2.getValue(type).associate { it.metadata.clientRecordId to it.metadata.id }
            assertEquals("${type.simpleName}: Health Connect ids after the second write", before, after)
        }
        result("no_duplicate", "ok records=${read2.values.sumOf { it.size }}")
    }
    /** One record per expected client record id and type, with the mapped content. */
    private fun assertMatchesExpected(read: Map<KClass<out Record>, List<Record>>) {
        for (type in TYPES) {
            val want = expected.filter { type.isInstance(it) }.map { it.metadata.clientRecordId }
            val got = read.getValue(type).map { it.metadata.clientRecordId }
            assertEquals("${type.simpleName} client record ids", want.sortedBy { it }, got.sortedBy { it })
            result("read.${type.simpleName}", got.size.toString())
        }
        val w = expected.filterIsInstance<ExerciseSessionRecord>().single()
        val r = read.getValue(ExerciseSessionRecord::class).single() as ExerciseSessionRecord
        assertEquals(HealthMapper.clientRecordId(record.id, HealthMapper.KIND_SESSION, 0), r.metadata.clientRecordId)
        assertEquals(HealthMapper.CLIENT_RECORD_VERSION, r.metadata.clientRecordVersion)
        assertEquals(ExerciseSessionRecord.EXERCISE_TYPE_SOCCER, r.exerciseType)
        assertEquals(w.title, r.title)
        assertEquals(w.notes, r.notes)
        assertEquals(w.startTime, r.startTime)
        assertEquals(w.endTime, r.endTime)
        assertEquals("laps", record.periods.size, r.laps.size)
        assertEquals(w.laps.map { it.startTime to it.endTime }, r.laps.map { it.startTime to it.endTime })
        val route = r.exerciseRouteResult
        assertTrue("route result is ${route.javaClass.simpleName}", route is ExerciseRouteResult.Data)
        val wRoute = (w.exerciseRouteResult as ExerciseRouteResult.Data).exerciseRoute.route
        val rRoute = (route as ExerciseRouteResult.Data).exerciseRoute.route
        assertTrue("fixture route is empty", wRoute.isNotEmpty())
        assertEquals("route size", wRoute.size, rRoute.size)
        wRoute.zip(rRoute).forEach { (a, b) ->
            assertEquals(a.time, b.time)
            assertEquals(a.latitude, b.latitude, 1e-9)
            assertEquals(a.longitude, b.longitude, 1e-9)
            assertEquals(a.horizontalAccuracy?.inMeters ?: -1.0, b.horizontalAccuracy?.inMeters ?: -1.0, 1e-6)
        }
        result("route_points", rRoute.size.toString())
        val wHr = expected.filterIsInstance<HeartRateRecord>()
        assertTrue("fixture has no heart rate", wHr.isNotEmpty())
        for (a in wHr) {
            val b = read.getValue(HeartRateRecord::class).single { it.metadata.clientRecordId == a.metadata.clientRecordId } as HeartRateRecord
            assertEquals(a.startTime to a.endTime, b.startTime to b.endTime)
            assertEquals(a.samples.map { it.time to it.beatsPerMinute }, b.samples.map { it.time to it.beatsPerMinute })
        }
        result("hr_samples", wHr.sumOf { it.samples.size }.toString())
    }
    private suspend fun readAll(): Map<KClass<out Record>, List<Record>> = TYPES.associateWith { readOwn(it) }
    /**
     * Records of this app with one of the expected client record ids, in the Match's time window.
     * The request names this app as the only data origin: without `READ_*` permissions Health
     * Connect allows only a self-read, and a request with no origin filter asks for every app's
     * data, which it may reject with "Caller does not have permission to read data ... from other
     * applications" (seen on the API 34 phone emulator, run 20261214-213317-5c152848).
     */
    private suspend fun readOwn(type: KClass<out Record>): List<Record> {
        val from = Instant.ofEpochMilli(record.startEpochMs).minus(Duration.ofMinutes(5))
        val to = Instant.ofEpochMilli(record.endEpochMs).plus(Duration.ofMinutes(5))
        val cids = expected.mapNotNull { it.metadata.clientRecordId }.toSet()
        return client.readRecords(ReadRecordsRequest(type, TimeRangeFilter.between(from, to), dataOriginFilter = setOf(DataOrigin(pkg)))).records
            .filter { it.metadata.dataOrigin.packageName == pkg && it.metadata.clientRecordId in cids }
    }
    private suspend fun deleteOwn() {
        for (type in TYPES) {
            val cids = expected.filter { type.isInstance(it) }.mapNotNull { it.metadata.clientRecordId }
            if (cids.isNotEmpty()) client.deleteRecords(type, recordIdsList = emptyList(), clientRecordIdsList = cids)
        }
    }
    private fun shell(cmd: String): String {
        val pfd: ParcelFileDescriptor = inst.uiAutomation.executeShellCommand(cmd)
        return ParcelFileDescriptor.AutoCloseInputStream(pfd).use { (it as FileInputStream).readBytes().decodeToString() }
    }
    private fun result(key: String, value: String) {
        Log.i(TAG, "RESULT $key=$value")
    }
    private companion object {
        const val TAG = "HC66"
        val TYPES: List<KClass<out Record>> = listOf(
            ExerciseSessionRecord::class, HeartRateRecord::class, SpeedRecord::class,
            DistanceRecord::class, TotalCaloriesBurnedRecord::class,
        )
        fun decode(bytes: ByteArray): MatchRecord = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record
        /** The fixture moved to start 3 hours ago (whole minutes); every epoch field moves by the same delta. */
        fun recent(r: MatchRecord): MatchRecord {
            val start = Instant.now().minus(Duration.ofHours(3)).truncatedTo(ChronoUnit.MINUTES).toEpochMilli()
            val d = start - r.startEpochMs
            return r.copy(
                startEpochMs = r.startEpochMs + d,
                endEpochMs = r.endEpochMs + d,
                periods = r.periods.map { it.copy(kickoffEpochMs = it.kickoffEpochMs + d, endEpochMs = it.endEpochMs + d) },
                route = r.route.map { it.copy(epochMs = it.epochMs + d) },
                hr = r.hr.map { it.copy(epochMs = it.epochMs + d) },
            )
        }
    }
}
