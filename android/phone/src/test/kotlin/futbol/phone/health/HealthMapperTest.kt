package futbol.phone.health

import android.app.Application
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import futbol.core.present.HealthNotes
import futbol.core.record.HrSample
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.core.record.RoutePoint
import futbol.phone.Fixtures
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Task 6.3: [HealthMapper] over the shared Match_Record fixtures (plan 6.3 tests, finding 14). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class HealthMapperTest {
    private val utc = ZoneOffset.UTC

    private fun record(name: String): MatchRecord =
        (MatchRecordCodec.decode(Fixtures.matchRecord(name)) as MatchRecordCodec.Decoded.Ok).record

    private fun map(r: MatchRecord): List<Record> = HealthMapper.map(r, utc)

    private fun session(rs: List<Record>) = rs.filterIsInstance<ExerciseSessionRecord>().single()

    private fun routeSize(s: ExerciseSessionRecord): Int =
        (s.exerciseRouteResult as? ExerciseRouteResult.Data)?.exerciseRoute?.route?.size ?: 0

    private val synced = listOf("valid-regulation", "valid-knockout-et-shootout", "valid-pitch-loop", "valid-lost", "valid-score-off")

    @Test
    fun kinds_ids_and_versions() {
        for (name in synced) {
            val r = record(name)
            val rs = map(r)
            val ids = rs.map { it.metadata.clientRecordId!! }
            assertEquals(name, ids.size, ids.toSet().size)
            assertEquals(name, ids, map(r).map { it.metadata.clientRecordId })
            assertEquals(name, "${r.id}-session-0", session(rs).metadata.clientRecordId)
            assertTrue(name, ids.all { Regex("${r.id}-(session|hr|speed|distance|calories)-\\d+").matches(it) })
            rs.forEach {
                assertEquals(name, 1L, it.metadata.clientRecordVersion)
                assertEquals(name, Metadata.RECORDING_METHOD_ACTIVELY_RECORDED, it.metadata.recordingMethod)
                assertEquals(name, Device.TYPE_WATCH, it.metadata.device?.type)
            }
            val hrPeriods = r.periods.count { p -> r.hr.any { it.epochMs >= p.kickoffEpochMs && it.epochMs < p.endEpochMs } }
            assertEquals(name, hrPeriods, rs.filterIsInstance<HeartRateRecord>().size)
            assertEquals(name, if (r.totals.distanceM != null) 1 else 0, rs.filterIsInstance<DistanceRecord>().size)
            assertEquals(name, if (r.totals.calories != null) 1 else 0, rs.filterIsInstance<TotalCaloriesBurnedRecord>().size)
        }
    }

    @Test
    fun session_laps_notes_and_times() {
        for (name in synced) {
            val r = record(name)
            val s = session(map(r))
            assertEquals(ExerciseSessionRecord.EXERCISE_TYPE_SOCCER, s.exerciseType)
            assertEquals(HealthNotes.format(r), s.notes)
            assertEquals(Instant.ofEpochMilli(r.startEpochMs), s.startTime)
            assertEquals(Instant.ofEpochMilli(r.endEpochMs), s.endTime)
            assertEquals(
                r.periods.map { it.kickoffEpochMs to it.endEpochMs },
                s.laps.map { it.startTime.toEpochMilli() to it.endTime.toEpochMilli() },
            )
        }
    }

    @Test
    fun zone_offset_of_the_device_zone() {
        val s = session(HealthMapper.map(record("valid-regulation"), ZoneId.of("Europe/Madrid")))
        assertEquals(ZoneOffset.ofHours(1), s.startZoneOffset) // 1 March: CET
    }

    @Test
    fun titles() {
        assertEquals("Futbol 2-1", session(map(record("valid-regulation"))).title)
        assertEquals("Futbol 2-2 (4-3 pen)", session(map(record("valid-knockout-et-shootout"))).title)
        assertEquals("Futbol", session(map(record("valid-score-off"))).title)
    }

    @Test
    fun speed_samples_from_route_speed() {
        for (name in synced) {
            val r = record(name)
            val speed = map(r).filterIsInstance<SpeedRecord>().associateBy { it.metadata.clientRecordId }
            r.periods.forEachIndexed { n, p ->
                val expected = r.route.filter { it.speedMps != null && it.epochMs >= p.kickoffEpochMs && it.epochMs < p.endEpochMs }
                val rec = speed["${r.id}-speed-$n"]
                if (expected.isEmpty()) {
                    assertNull("$name period $n", rec)
                } else {
                    assertEquals("$name period $n", expected.map { it.epochMs to it.speedMps }, rec!!.samples.map { it.time.toEpochMilli() to it.speed.inMetersPerSecond })
                }
            }
        }
        // valid-lost has no route speed at all: no SpeedRecord.
        assertTrue(map(record("valid-lost")).none { it is SpeedRecord })
    }

    @Test
    fun route_with_accuracy() {
        val r = record("valid-pitch-loop")
        val route = (session(map(r)).exerciseRouteResult as ExerciseRouteResult.Data).exerciseRoute.route
        val inside = r.route.filter { it.epochMs >= r.startEpochMs && it.epochMs < r.endEpochMs }
        assertEquals(inside.size, route.size)
        assertEquals(inside[0].accuracyM!!, route[0].horizontalAccuracy!!.inMeters, 1e-9)
        assertEquals(0, routeSize(session(map(record("valid-regulation").copy(route = emptyList())))))
    }

    @Test
    fun garmin_and_imported_map_to_nothing() {
        val imported = record("valid-imported-fit")
        assertEquals(emptyList<Record>(), map(imported))
        val regulation = record("valid-regulation")
        assertEquals(emptyList<Record>(), map(regulation.copy(app = MatchRecord.APP_GARMIN)))
        assertEquals(emptyList<Record>(), map(regulation.copy(importRef = imported.importRef)))
    }

    @Test
    fun null_distance_gives_no_distance_record() {
        val r = record("valid-regulation")
        val rs = map(r.copy(totals = r.totals.copy(distanceM = null)))
        assertTrue(rs.none { it is DistanceRecord })
        assertEquals(1, rs.filterIsInstance<TotalCaloriesBurnedRecord>().size)
    }

    @Test
    fun null_calories_gives_no_calories_record() {
        val r = record("valid-regulation")
        val rs = map(r.copy(totals = r.totals.copy(calories = null)))
        assertTrue(rs.none { it is TotalCaloriesBurnedRecord })
        assertEquals(8350.2, rs.filterIsInstance<DistanceRecord>().single().distance.inMeters, 1e-9)
    }

    @Test
    fun sample_at_start_kept_and_at_end_dropped() {
        val r = record("valid-regulation")
        val p0 = r.periods[0]
        val last = r.periods.last()
        val b = r.copy(
            hr = listOf(HrSample(p0.kickoffEpochMs, 100), HrSample(p0.endEpochMs, 101), HrSample(r.endEpochMs, 102)),
            route = listOf(
                RoutePoint(r.startEpochMs, 40.0, -3.0, 5.0, 3.0),
                RoutePoint(p0.endEpochMs, 40.0, -3.0, 5.0, 3.5),
                RoutePoint(r.endEpochMs, 40.0, -3.0, 5.0, 4.0),
                RoutePoint(r.endEpochMs + 1000, 40.0, -3.0, 5.0, 4.5),
            ),
        )
        assertEquals(r.startEpochMs, p0.kickoffEpochMs)
        assertEquals(r.endEpochMs, last.endEpochMs)
        val rs = map(b)
        val hr = rs.filterIsInstance<HeartRateRecord>()
        assertEquals(listOf("${r.id}-hr-0"), hr.map { it.metadata.clientRecordId })
        assertEquals(listOf(p0.kickoffEpochMs), hr.single().samples.map { it.time.toEpochMilli() })
        val speed = rs.filterIsInstance<SpeedRecord>()
        assertEquals(listOf("${r.id}-speed-0"), speed.map { it.metadata.clientRecordId })
        assertEquals(listOf(r.startEpochMs), speed.single().samples.map { it.time.toEpochMilli() })
        // The route at the end of Period 1 is inside the session (the Break); the one at the session end is not.
        assertEquals(2, routeSize(session(rs)))
    }
}
