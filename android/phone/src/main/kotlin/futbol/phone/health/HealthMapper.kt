package futbol.phone.health

import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Velocity
import futbol.core.present.HealthNotes
import futbol.core.record.MatchRecord
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * Pure mapping of a synced Match_Record to Health Connect records (design "Health store mapping",
 * phase 6 phone plan D5). No `HealthConnectClient`: the JVM tests run it over the shared fixtures.
 *
 * - One `ExerciseSessionRecord` (soccer, title with the score, `notes` from [HealthNotes.format],
 *   one lap per Period, the route), one `HeartRateRecord` and one `SpeedRecord` per Period
 *   (skipped when empty), one `DistanceRecord` and one `TotalCaloriesBurnedRecord` over the Match
 *   (skipped when the total is null).
 * - Every time range is start-inclusive, end-exclusive: a sample at the start is kept, one at the
 *   end is dropped, samples outside the interval are dropped.
 * - Client record ids `<matchId>-<kind>-<n>`, all with [CLIENT_RECORD_VERSION] (S8: an equal
 *   version overwrites, so a retry with changed content replaces the stored record).
 * - Garmin records and imports are never written ([shouldWrite]); [map] returns an empty list.
 */
object HealthMapper {
    const val CLIENT_RECORD_VERSION = 1L

    const val KIND_SESSION = "session"
    const val KIND_HR = "hr"
    const val KIND_SPEED = "speed"
    const val KIND_DISTANCE = "distance"
    const val KIND_CALORIES = "calories"

    /** Synced watch records only: not `app = garmin` and no `import` reference. */
    fun shouldWrite(record: MatchRecord): Boolean =
        record.app != MatchRecord.APP_GARMIN && record.importRef == null

    fun clientRecordId(matchId: String, kind: String, n: Int): String = "$matchId-$kind-$n"

    /** "Futbol H-A", "Futbol H-A (pH-pA pen)", or "Futbol" when the score is off. */
    fun title(record: MatchRecord): String {
        val s = record.score ?: return "Futbol"
        val pen = record.shootout?.let { " (${it.home}-${it.away} pen)" } ?: ""
        return "Futbol ${s.home}-${s.away}$pen"
    }

    fun map(record: MatchRecord, zone: ZoneId = ZoneId.systemDefault()): List<Record> {
        if (!shouldWrite(record)) return emptyList()
        val id = record.id
        val start = Instant.ofEpochMilli(record.startEpochMs)
        val end = Instant.ofEpochMilli(record.endEpochMs)
        val startOff = offset(zone, start)
        val endOff = offset(zone, end)
        fun meta(kind: String, n: Int) = Metadata.activelyRecorded(
            device = Device(type = Device.TYPE_WATCH),
            clientRecordId = clientRecordId(id, kind, n),
            clientRecordVersion = CLIENT_RECORD_VERSION,
        )
        fun inSession(t: Long) = t >= record.startEpochMs && t < record.endEpochMs

        val locations = record.route.filter { inSession(it.epochMs) }.map {
            ExerciseRoute.Location(
                time = Instant.ofEpochMilli(it.epochMs),
                latitude = it.lat,
                longitude = it.lon,
                horizontalAccuracy = it.accuracyM?.let { a -> Length.meters(a) },
            )
        }
        val out = ArrayList<Record>()
        out += ExerciseSessionRecord(
            startTime = start, startZoneOffset = startOff, endTime = end, endZoneOffset = endOff,
            metadata = meta(KIND_SESSION, 0),
            exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_SOCCER,
            title = title(record),
            notes = HealthNotes.format(record),
            laps = record.periods.map {
                ExerciseLap(startTime = Instant.ofEpochMilli(it.kickoffEpochMs), endTime = Instant.ofEpochMilli(it.endEpochMs))
            },
            exerciseRoute = if (locations.isEmpty()) null else ExerciseRoute(locations),
        )
        record.periods.forEachIndexed { n, p ->
            fun inPeriod(t: Long) = t >= p.kickoffEpochMs && t < p.endEpochMs && inSession(t)
            val pStart = Instant.ofEpochMilli(p.kickoffEpochMs)
            val pEnd = Instant.ofEpochMilli(p.endEpochMs)
            val hr = record.hr.filter { inPeriod(it.epochMs) }
            if (hr.isNotEmpty()) {
                out += HeartRateRecord(
                    startTime = pStart, startZoneOffset = offset(zone, pStart),
                    endTime = pEnd, endZoneOffset = offset(zone, pEnd),
                    samples = hr.map { HeartRateRecord.Sample(Instant.ofEpochMilli(it.epochMs), it.bpm.toLong()) },
                    metadata = meta(KIND_HR, n),
                )
            }
            val speed = record.route.filter { it.speedMps != null && inPeriod(it.epochMs) }
            if (speed.isNotEmpty()) {
                out += SpeedRecord(
                    startTime = pStart, startZoneOffset = offset(zone, pStart),
                    endTime = pEnd, endZoneOffset = offset(zone, pEnd),
                    samples = speed.map { SpeedRecord.Sample(Instant.ofEpochMilli(it.epochMs), Velocity.metersPerSecond(it.speedMps!!)) },
                    metadata = meta(KIND_SPEED, n),
                )
            }
        }
        record.totals.distanceM?.let {
            out += DistanceRecord(
                startTime = start, startZoneOffset = startOff, endTime = end, endZoneOffset = endOff,
                distance = Length.meters(it), metadata = meta(KIND_DISTANCE, 0),
            )
        }
        record.totals.calories?.let {
            out += TotalCaloriesBurnedRecord(
                startTime = start, startZoneOffset = startOff, endTime = end, endZoneOffset = endOff,
                energy = Energy.kilocalories(it), metadata = meta(KIND_CALORIES, 0),
            )
        }
        return out
    }

    private fun offset(zone: ZoneId, t: Instant): ZoneOffset = zone.rules.getOffset(t)
}
