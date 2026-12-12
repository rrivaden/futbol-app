package futbol.core.fit

import futbol.core.SettingsModel
import futbol.core.fit.FitActivity.DevKey
import futbol.core.record.HrSample
import futbol.core.record.ImportRef
import futbol.core.record.MatchRecord
import futbol.core.record.RecordPeriod
import futbol.core.record.RecordSettings
import futbol.core.record.RecordShootout
import futbol.core.record.RecordTotals
import futbol.core.record.RoutePoint
import futbol.core.record.TeamScore
import java.util.UUID

/**
 * Maps a Garmin_App [FitActivity] to a [MatchRecord] (design "Garmin FIT import" step 4, the
 * mapping table; Requirements 21.2, 21.3). No match rule runs and the mapper does not validate:
 * the caller runs `MatchRecordValidator` on the result (design step 5).
 *
 * Check order (plan D10 and review finding 9): file type and session ([Result.Failed]), then the
 * Futbol check ([Result.NotFutbol]), then the `file_id` parts and the other required values
 * ([Result.Failed]).
 *
 * - Futbol check: a `developer_data_id` with application id [GARMIN_APP_ID] and field
 *   descriptions from that index for session field 2 `half_length` and lap field 0 `period`.
 * - Times: epoch ms = (FIT seconds + 631 065 600)·1000; durations round(seconds·1000).
 * - Per-Period stats from the records with `kickoff ≤ t ≤ end`: distance = last − first non-null
 *   record distance, avgHr = (sum + n/2)/n, maxHr and maxSpeedMps the maxima; null without values.
 * - `fitActivityId` = `<manufacturer>-<product>-<serial_number>-<time_created>` in decimal,
 *   `time_created` as raw FIT seconds.
 */
object FitImportMapper {
    const val GARMIN_APP_ID = "d5ab6c61-a7c3-46f6-9dad-a1ecb885baae"
    const val FILE_TYPE_ACTIVITY = 4
    const val FIT_EPOCH_OFFSET_S = 631_065_600L
    const val PEN_NOT_PLAYED = 255L

    // Developer field numbers (docs/fit-schema.md).
    const val F_PERIOD = 0
    const val F_STOPPAGE = 1
    const val F_HALF_LENGTH = 2
    const val F_NUM_PERIODS = 3
    const val F_POSITION = 4
    const val F_HOME_SCORE = 5
    const val F_AWAY_SCORE = 6
    const val F_ET_LENGTH = 7
    const val F_PEN_HOME = 8
    const val F_PEN_AWAY = 9
    const val F_PLAYING = 10
    const val F_SIDELINE = 11
    const val F_TOTAL_PLAYING = 12
    const val F_TOTAL_SIDELINE = 13

    sealed class Result {
        data class Mapped(val record: MatchRecord) : Result()
        /** "Not a Futbol activity". */
        data object NotFutbol : Result()
        /** "Import failed"; [reason] names the missing or wrong value (for the W log). */
        data class Failed(val reason: String) : Result()
    }

    private class Fail(val reason: String) : Exception(null, null, false, false)

    fun epochMs(fitSeconds: Long): Long = (fitSeconds + FIT_EPOCH_OFFSET_S) * 1000

    fun degrees(semicircles: Int): Double = semicircles.toDouble() * 180.0 / 2147483648.0

    private fun ms(seconds: Double): Long = Math.round(seconds * 1000)

    /** The Garmin_App developer data index, or null when the Futbol check fails. */
    fun futbolDevIndex(a: FitActivity): Int? =
        a.developerDataIds.firstOrNull { d ->
            d.applicationId.equals(GARMIN_APP_ID, ignoreCase = true) &&
                a.fieldDescriptions.any { it.devIndex == d.index && it.fieldNumber == F_HALF_LENGTH && it.name == "half_length" } &&
                a.fieldDescriptions.any { it.devIndex == d.index && it.fieldNumber == F_PERIOD && it.name == "period" }
        }?.index

    fun map(activity: FitActivity, existingId: String?, newId: () -> String = { UUID.randomUUID().toString() }): Result {
        if (activity.fileId.type != FILE_TYPE_ACTIVITY) return Result.Failed("file_type")
        val session = activity.sessions.firstOrNull() ?: return Result.Failed("session")
        val dev = futbolDevIndex(activity) ?: return Result.NotFutbol
        return try {
            Result.Mapped(record(activity, session, dev, existingId ?: newId()))
        } catch (f: Fail) {
            Result.Failed(f.reason)
        }
    }

    private fun record(a: FitActivity, s: FitSession, dev: Int, id: String): MatchRecord {
        val f = a.fileId
        val fitId = listOf(f.manufacturer, f.product, f.serialNumber, f.timeCreated)
        if (fitId.any { it == null }) throw Fail("file_id")
        fun sDev(n: Int): Long? = s.dev[DevKey(dev, n)]
        val startS = s.startTime ?: throw Fail("session.start_time")
        val elapsedS = s.totalElapsedTimeS ?: throw Fail("session.total_elapsed_time")
        val start = epochMs(startS)
        val elapsed = ms(elapsedS)
        val halfLen = (sDev(F_HALF_LENGTH) ?: throw Fail("half_length")).toInt()
        val numPeriods = (sDev(F_NUM_PERIODS) ?: throw Fail("num_periods")).toInt()
        val position = (sDev(F_POSITION) ?: throw Fail("position")).toInt()
        val home = sDev(F_HOME_SCORE)
        val away = sDev(F_AWAY_SCORE)
        val et = sDev(F_ET_LENGTH)
        val etLen = if (et != null && et > 0) et.toInt() else minOf(SettingsModel.DEFAULT_ET_LEN, halfLen)

        data class Rec(val t: Long, val r: FitRecord)
        val records = a.records.mapNotNull { r -> r.timestamp?.let { Rec(epochMs(it), r) } }

        val periods = a.laps.map { lap ->
            fun lDev(n: Int): Long? = lap.dev[DevKey(dev, n)]
            val kickoff = epochMs(lap.startTime ?: throw Fail("lap.start_time"))
            val period = (lDev(F_PERIOD) ?: throw Fail("period")).toInt()
            val playing = lDev(F_PLAYING)?.let { it * 1000 } ?: ms(lap.totalTimerTimeS ?: 0.0)
            val sideline = (lDev(F_SIDELINE) ?: 0L) * 1000
            val duration = playing + sideline
            val end = kickoff + duration
            val inside = records.filter { it.t in kickoff..end }.map { it.r }
            val dists = inside.mapNotNull { it.distanceM }
            val hrs = inside.mapNotNull { it.heartRate }
            RecordPeriod(
                period = period,
                kickoffEpochMs = kickoff,
                endEpochMs = end,
                durationMs = duration,
                stoppageMs = (lDev(F_STOPPAGE) ?: 0L) * 1000,
                playingMs = playing,
                sidelineMs = sideline,
                distanceM = if (dists.isEmpty()) null else dists.last() - dists.first(),
                avgHr = if (hrs.isEmpty()) null else ((hrs.sumOf { it.toLong() } + hrs.size / 2) / hrs.size).toInt(),
                maxHr = hrs.maxOrNull(),
                maxSpeedMps = inside.mapNotNull { it.enhancedSpeedMps }.maxOrNull(),
            )
        }
        val ph = sDev(F_PEN_HOME)
        val pa = sDev(F_PEN_AWAY)
        val route = records.filter { (t, r) ->
            r.latSemicircles != null && r.lonSemicircles != null && periods.any { t >= it.kickoffEpochMs && t <= it.endEpochMs }
        }.map { (t, r) -> RoutePoint(t, degrees(r.latSemicircles!!), degrees(r.lonSemicircles!!), r.gpsAccuracyM, r.enhancedSpeedMps) }

        return MatchRecord(
            id = id,
            app = MatchRecord.APP_GARMIN,
            appVersion = a.developerDataIds.first { it.index == dev }.applicationVersion?.toString(),
            startEpochMs = start,
            endEpochMs = start + elapsed,
            endReason = null,
            importRef = ImportRef(fitId.joinToString("-")),
            settings = RecordSettings(
                halfLen = halfLen,
                numPeriods = numPeriods,
                etLen = etLen,
                knockoutAtKickoff = et != null,
                scoreOn = home != null,
                position = position,
            ),
            periods = periods,
            totals = RecordTotals(
                playingMs = sDev(F_TOTAL_PLAYING)?.let { it * 1000 } ?: periods.sumOf { it.playingMs },
                sidelineMs = sDev(F_TOTAL_SIDELINE)?.let { it * 1000 } ?: periods.sumOf { it.sidelineMs },
                elapsedMs = elapsed,
                distanceM = s.totalDistanceM,
                avgHr = s.avgHr,
                maxHr = s.maxHr,
                maxSpeedMps = s.enhancedMaxSpeedMps,
                calories = s.totalCalories,
            ),
            score = if (home != null && away != null) TeamScore(home.toInt(), away.toInt()) else null,
            shootout = if (ph != null && pa != null && ph != PEN_NOT_PLAYED && pa != PEN_NOT_PLAYED) RecordShootout(ph.toInt(), pa.toInt()) else null,
            route = route,
            hr = records.mapNotNull { (t, r) -> r.heartRate?.let { HrSample(t, it) } },
        )
    }
}
