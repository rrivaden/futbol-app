package futbol.spike.s8

import android.os.Build
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Velocity
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.FixMethodOrder
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.MethodSorters
import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit
import kotlin.math.cos
import kotlin.math.sin
import kotlin.reflect.KClass

/**
 * Spike S8 (design "Spikes (phase 0)"). Writes the records of the design's Health store mapping for a
 * fixture two-Period Match, reads them back by client record id, and checks that a repeated insert
 * upserts. Findings are logged as `S8 RESULT key=value` lines (tag S8) that run-s8.sh collects.
 * Run once per flavor: writeonly (only WRITE_* declared and granted) and readback (READ_* too).
 * No coordinates, HR values or scores are logged.
 */
@RunWith(AndroidJUnit4::class)
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class S8HealthConnectTest {

    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val pkg = context.packageName
    private val client by lazy { HealthConnectClient.getOrCreate(context) }

    @Test
    fun t1_environment() {
        val status = HealthConnectClient.getSdkStatus(context)
        result("variant", pkg.substringAfterLast('.'))
        result("api", Build.VERSION.SDK_INT.toString())
        result("fingerprint", Build.FINGERPRINT)
        result("sdk_status", when (status) {
            HealthConnectClient.SDK_AVAILABLE -> "SDK_AVAILABLE"
            HealthConnectClient.SDK_UNAVAILABLE -> "SDK_UNAVAILABLE"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "PROVIDER_UPDATE_REQUIRED"
            else -> "unknown($status)"
        })
        assertEquals("Health Connect not available", HealthConnectClient.SDK_AVAILABLE, status)
        val granted = runBlocking { client.permissionController.getGrantedPermissions() }
        result("granted", granted.sorted().joinToString(",") { it.removePrefix("android.permission.health.") })
    }

    /** Inserts the fixture, then tries each read on its own so a denial is recorded per type. */
    @Test
    fun t2_readProbe() = runBlocking<Unit> {
        deleteFixture()
        client.insertRecords(fixture(version = 1, title = TITLE))
        for (type in TYPES) {
            try {
                val n = readOwn(type).size
                result("read.${type.simpleName}", "ok count=$n")
            } catch (e: SecurityException) {
                result("read.${type.simpleName}", "denied: ${e.message}")
            }
        }
        try {
            val s = readOwn(ExerciseSessionRecord::class).firstOrNull() as ExerciseSessionRecord?
            result("route_result", when (val r = s?.exerciseRouteResult) {
                null -> "no session"
                is ExerciseRouteResult.Data -> "Data"
                is ExerciseRouteResult.ConsentRequired -> "ConsentRequired"
                is ExerciseRouteResult.NoData -> "NoData"
                else -> r.javaClass.simpleName
            })
        } catch (e: SecurityException) {
            result("route_result", "denied")
        }
    }

    /** Pass condition part 1: what is read back equals what was written. */
    @Test
    fun t3_roundTrip() = runBlocking<Unit> {
        deleteFixture()
        val written = fixture(version = 1, title = TITLE)
        val ids = client.insertRecords(written).recordIdsList
        assertEquals(written.size, ids.size)
        val read = try {
            TYPES.associateWith { readOwn(it) }
        } catch (e: SecurityException) {
            result("round_trip", "denied")
            throw AssertionError("read-back denied without READ_* permissions: ${e.message}", e)
        }
        for (type in TYPES) {
            val expected = written.filter { type.isInstance(it) }
            assertEquals("${type.simpleName} count", expected.size, read.getValue(type).size)
        }
        val wSession = written.filterIsInstance<ExerciseSessionRecord>().single()
        val rSession = read.getValue(ExerciseSessionRecord::class).single() as ExerciseSessionRecord
        assertEquals(wSession.exerciseType, rSession.exerciseType)
        assertEquals(wSession.title, rSession.title)
        assertEquals(wSession.notes, rSession.notes)
        assertEquals(wSession.startTime, rSession.startTime)
        assertEquals(wSession.endTime, rSession.endTime)
        assertEquals(wSession.laps.map { it.startTime to it.endTime }, rSession.laps.map { it.startTime to it.endTime })
        assertEquals(1, rSession.metadata.clientRecordVersion)
        assertEquals(Metadata.RECORDING_METHOD_ACTIVELY_RECORDED, rSession.metadata.recordingMethod)
        assertEquals(Device.TYPE_WATCH, rSession.metadata.device?.type)
        val route = rSession.exerciseRouteResult
        assertTrue("route result is ${route.javaClass.simpleName}", route is ExerciseRouteResult.Data)
        // connect-client 1.1.0 has no public exerciseRoute getter; a record built with a
        // route reports it as exerciseRouteResult = Data(route).
        val wRoute = (wSession.exerciseRouteResult as ExerciseRouteResult.Data).exerciseRoute.route
        val rRoute = (route as ExerciseRouteResult.Data).exerciseRoute.route
        assertEquals("route size", wRoute.size, rRoute.size)
        wRoute.zip(rRoute).forEach { (w, r) ->
            assertEquals(w.time, r.time)
            assertEquals(w.latitude, r.latitude, 1e-9)
            assertEquals(w.longitude, r.longitude, 1e-9)
            assertEquals(w.horizontalAccuracy!!.inMeters, r.horizontalAccuracy!!.inMeters, 1e-6)
        }
        for (cid in listOf(cid("hr", 0), cid("hr", 1))) {
            val w = written.filterIsInstance<HeartRateRecord>().single { it.metadata.clientRecordId == cid }
            val r = read.getValue(HeartRateRecord::class).single { it.metadata.clientRecordId == cid } as HeartRateRecord
            assertEquals(w.samples.map { it.time to it.beatsPerMinute }, r.samples.map { it.time to it.beatsPerMinute })
        }
        for (cid in listOf(cid("speed", 0), cid("speed", 1))) {
            val w = written.filterIsInstance<SpeedRecord>().single { it.metadata.clientRecordId == cid }
            val r = read.getValue(SpeedRecord::class).single { it.metadata.clientRecordId == cid } as SpeedRecord
            assertEquals(w.samples.size, r.samples.size)
            w.samples.zip(r.samples).forEach { (a, b) ->
                assertEquals(a.time, b.time)
                assertEquals(a.speed.inMetersPerSecond, b.speed.inMetersPerSecond, 1e-6)
            }
        }
        val rDist = read.getValue(DistanceRecord::class).single() as DistanceRecord
        assertEquals(DISTANCE_M, rDist.distance.inMeters, 1e-6)
        val rCal = read.getValue(TotalCaloriesBurnedRecord::class).single() as TotalCaloriesBurnedRecord
        assertEquals(KCAL, rCal.energy.inKilocalories, 1e-3)
        result("round_trip", "equal (session, ${rSession.laps.size} laps, ${rRoute.size} route points, HR, speed, distance, calories)")
    }

    /** Pass condition part 2: a repeated insert with the same client record ids gives no duplicate. */
    @Test
    fun t4_upsert() = runBlocking<Unit> {
        deleteFixture()
        client.insertRecords(fixture(version = 1, title = TITLE))
        val firstIds = readOwn(ExerciseSessionRecord::class).map { it.metadata.id }

        client.insertRecords(fixture(version = 1, title = TITLE))
        assertNoDuplicates("identical v1 retry")
        val afterRetry = readOwn(ExerciseSessionRecord::class).map { it.metadata.id }
        result("upsert.same_hc_id", (firstIds == afterRetry).toString())

        client.insertRecords(fixture(version = 1, title = "$TITLE changed"))
        assertNoDuplicates("v1 with changed title")
        result("upsert.same_version_change_applied", (sessionTitle() == "$TITLE changed").toString())

        client.insertRecords(fixture(version = 2, title = "$TITLE v2"))
        assertNoDuplicates("v2")
        result("upsert.higher_version_change_applied", (sessionTitle() == "$TITLE v2").toString())
        result("upsert", "no duplicate")
    }

    // --- helpers ---

    private suspend fun assertNoDuplicates(step: String) {
        for (type in TYPES) {
            val byCid = readOwn(type).groupingBy { it.metadata.clientRecordId }.eachCount()
            byCid.forEach { (cid, n) -> assertEquals("$step: $cid duplicated", 1, n) }
            val expected = fixture(1, TITLE).count { type.isInstance(it) }
            assertEquals("$step: ${type.simpleName} count", expected, byCid.size)
        }
    }

    private suspend fun sessionTitle(): String? =
        (readOwn(ExerciseSessionRecord::class).single() as ExerciseSessionRecord).title

    /** Records written by this app with one of the fixture client record ids. */
    private suspend fun readOwn(type: KClass<out Record>): List<Record> {
        val response = client.readRecords(
            ReadRecordsRequest(type, TimeRangeFilter.between(BASE.minus(Duration.ofMinutes(5)), BASE.plus(Duration.ofMinutes(60))))
        )
        val ids = fixture(1, TITLE).mapNotNull { it.metadata.clientRecordId }.toSet()
        return response.records.filter { it.metadata.dataOrigin.packageName == pkg && it.metadata.clientRecordId in ids }
    }

    private suspend fun deleteFixture() {
        for (type in TYPES) {
            val cids = fixture(1, TITLE).filter { type.isInstance(it) }.mapNotNull { it.metadata.clientRecordId }
            client.deleteRecords(type, recordIdsList = emptyList(), clientRecordIdsList = cids)
        }
    }

    private fun result(key: String, value: String) {
        Log.i(TAG, "RESULT $key=$value")
    }

    companion object {
        private const val TAG = "S8"
        private const val MATCH_ID = "5a8e0000-0000-4000-8000-000000000008"
        private const val TITLE = "Futbol 2-2 (4-3 pen)"
        private const val NOTES = "1st half: Play 18:40, Sideline 1:20, Stoppage +0:30\n" +
            "2nd half: Play 19:10, Sideline 0:50, Stoppage +0:45\nTotal: Play 37:50, Sideline 2:10"
        private const val DISTANCE_M = 4321.5
        private const val KCAL = 512.25
        private val UTC = ZoneOffset.UTC
        private val TYPES = listOf(
            ExerciseSessionRecord::class, HeartRateRecord::class, SpeedRecord::class,
            DistanceRecord::class, TotalCaloriesBurnedRecord::class,
        )

        /** Fixed for the whole run so every test addresses the same records. */
        private val BASE: Instant = Instant.now().minus(Duration.ofHours(2)).truncatedTo(ChronoUnit.MINUTES)

        /** Periods: kickoff to end of Period, in minutes from BASE (two 20-minute halves, 5-minute break). */
        private val PERIODS = listOf(0L to 20L, 25L to 45L)

        private fun cid(kind: String, n: Int) = "$MATCH_ID-$kind-$n"

        private fun meta(kind: String, n: Int, version: Long) = Metadata.activelyRecorded(
            device = Device(type = Device.TYPE_WATCH),
            clientRecordId = cid(kind, n),
            clientRecordVersion = version,
        )

        private fun at(min: Long, sec: Long = 0) = BASE.plus(Duration.ofMinutes(min)).plusSeconds(sec)

        /** The design's Health store mapping for a two-Period Match. */
        fun fixture(version: Long, title: String): List<Record> {
            val start = at(0)
            val end = at(46)
            // Route items every 10 s during play only (no samples in the Break), on a 105 x 68 m loop.
            val routeItems = PERIODS.flatMap { (a, b) ->
                (0 until (b - a) * 6).map { i -> at(a, i * 10) to i }
            }
            val route = ExerciseRoute(routeItems.map { (t, i) ->
                val th = i * 0.1
                ExerciseRoute.Location(
                    time = t,
                    latitude = 40.0 + 0.0003 * sin(th),
                    longitude = -3.0 + 0.0006 * cos(th),
                    horizontalAccuracy = Length.meters(4.0 + (i % 3)),
                )
            })
            val session = ExerciseSessionRecord(
                startTime = start, startZoneOffset = UTC, endTime = end, endZoneOffset = UTC,
                metadata = meta("session", 0, version),
                exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_SOCCER,
                title = title, notes = NOTES,
                laps = PERIODS.map { (a, b) -> ExerciseLap(startTime = at(a), endTime = at(b)) },
                exerciseRoute = route,
            )
            val hr = PERIODS.mapIndexed { n, (a, b) ->
                HeartRateRecord(
                    startTime = at(a), startZoneOffset = UTC, endTime = at(b), endZoneOffset = UTC,
                    samples = (0 until (b - a) * 12).map { i ->
                        HeartRateRecord.Sample(time = at(a, i * 5), beatsPerMinute = 120L + (i % 40))
                    },
                    metadata = meta("hr", n, version),
                )
            }
            // One speed sample per route item whose speed is known (every 7th is null, as the design allows).
            val speed = PERIODS.mapIndexed { n, (a, b) ->
                SpeedRecord(
                    startTime = at(a), startZoneOffset = UTC, endTime = at(b), endZoneOffset = UTC,
                    samples = (0 until (b - a) * 6).filter { it % 7 != 0L }.map { i ->
                        SpeedRecord.Sample(time = at(a, i * 10), speed = Velocity.metersPerSecond(3.0 + (i % 5) * 0.5))
                    },
                    metadata = meta("speed", n, version),
                )
            }
            val distance = DistanceRecord(
                startTime = start, startZoneOffset = UTC, endTime = end, endZoneOffset = UTC,
                distance = Length.meters(DISTANCE_M), metadata = meta("distance", 0, version),
            )
            val calories = TotalCaloriesBurnedRecord(
                startTime = start, startZoneOffset = UTC, endTime = end, endZoneOffset = UTC,
                energy = Energy.kilocalories(KCAL), metadata = meta("calories", 0, version),
            )
            return listOf(session) + hr + speed + listOf(distance, calories)
        }
    }
}
