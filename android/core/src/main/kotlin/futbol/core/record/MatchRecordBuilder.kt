package futbol.core.record

import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.MetricsSnapshot
import futbol.core.PeriodStats
import futbol.core.Shootout
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Builds a watch Match_Record from the controller's final read model plus the sample log
 * (design "Read model for the Match_Record builder"). The builder never edits the controller;
 * [Input.from] copies what it needs, so tests can also build an [Input] directly.
 */
object MatchRecordBuilder {
    /** The read model at Summary. Times are controller `nowMs` unless named epoch. */
    data class Input(
        val id: String,
        val app: String,
        val appVersion: String?,
        val endReason: String,
        val kickoffNowMs: Long,
        val kickoffEpochMs: Long,
        /** Last entry into Summary (after a Resume, the later one). */
        val summaryEntryNowMs: Long,
        val settings: MatchController.KickoffSettings,
        val periodTimes: List<MatchController.PeriodTimes>,
        val periodStats: List<PeriodStats>,
        /** Null when the score was off at kickoff. */
        val score: TeamScore?,
        val shootoutPlayed: Boolean,
        val shootoutKicks: List<Shootout.Kick>,
        /** Wall-clock elapsed at Summary; null falls back to the Match span. */
        val elapsedMs: Long?,
        val lastMetrics: MetricsSnapshot,
    ) {
        companion object {
            /**
             * Copies the read model of [c]. Null before the first kickoff or before Summary was
             * entered (no end time yet), or with no end reason.
             */
            fun from(c: MatchController, id: String, app: String, appVersion: String?): Input? {
                val kNow = c.kickoffNowMs() ?: return null
                val kEpoch = c.kickoffEpochMs() ?: return null
                val sNow = c.summaryEntryNowMs() ?: return null
                val ks = c.kickoffSettings() ?: return null
                val reason: MatchState.EndReason = c.endReason() ?: return null
                val sc = c.score()
                return Input(
                    id = id,
                    app = app,
                    appVersion = appVersion,
                    endReason = reason.name,
                    kickoffNowMs = kNow,
                    kickoffEpochMs = kEpoch,
                    summaryEntryNowMs = sNow,
                    settings = ks,
                    periodTimes = c.periodTimes(),
                    periodStats = c.periodStats(),
                    score = sc?.let { TeamScore(it.home(), it.away()) },
                    shootoutPlayed = c.shootout() != null,
                    shootoutKicks = c.shootoutKicks(),
                    elapsedMs = c.summaryElapsedMs() ?: c.lastMetrics().elapsedTimeMs,
                    lastMetrics = c.lastMetrics(),
                )
            }
        }
    }

    /** A Health Services `SPEED` sample (Wear), for the route speed fallback. */
    data class SpeedSample(val epochMs: Long, val mps: Double)

    /**
     * The record for [input] and the sample log. [speedSamples] is non-null only when the
     * capability set offers `SPEED`; see [fillSpeeds].
     */
    fun build(
        input: Input,
        route: List<RoutePoint>,
        hr: List<HrSample>,
        speedSamples: List<SpeedSample>? = null,
    ): MatchRecord {
        fun epoch(t: Long) = input.kickoffEpochMs + (t - input.kickoffNowMs)
        val start = input.kickoffEpochMs
        val end = maxOf(start, epoch(input.summaryEntryNowMs))
        val statsBy = input.periodStats.associateBy { it.period }
        val periods = input.periodTimes.sortedBy { it.period }.map { pt ->
            val s = statsBy[pt.period] ?: PeriodStats(pt.period)
            val k = epoch(pt.kickoffNowMs).coerceIn(start, end)
            // HR stats are kept as a pair (rules 24 and 25): when either is out of 20..250, or
            // the average exceeds the maximum, both become null, so the totals keep avg <= max.
            val avg = s.avgHr.inRange(20, 250)
            val max = s.maxHr.inRange(20, 250)
            val hrOk = avg != null && max != null && avg <= max
            RecordPeriod(
                period = pt.period,
                kickoffEpochMs = k,
                endEpochMs = epoch(pt.endNowMs ?: input.summaryEntryNowMs).coerceIn(k, end),
                durationMs = s.durationMs,
                stoppageMs = s.stoppageMs,
                playingMs = s.playingMs,
                sidelineMs = s.sidelineMs,
                distanceM = s.distanceM.inRange(0.0, 50_000.0),
                avgHr = if (hrOk) avg else null,
                maxHr = if (hrOk) max else null,
                maxSpeedMps = s.maxSpeedMps.inRange(0.0, 15.0),
            )
        }
        val kicks = input.shootoutKicks.map { ShootoutKick(it.home, it.scored) }
        val shootout = if (!input.shootoutPlayed) {
            null
        } else {
            RecordShootout(
                home = kicks.count { it.home && it.scored },
                away = kicks.count { !it.home && it.scored },
                kicks = kicks,
            )
        }
        val ks = input.settings
        val routeOut = fillSpeeds(
            route.filter { it.epochMs in start..end && it.accuracyM != null }.sortedBy { it.epochMs },
            speedSamples,
        ).filter { it.lat in -90.0..90.0 && it.lon in -180.0..180.0 && it.accuracyM!! in 0.0..50.0 }
            .take(MatchRecordValidator.MAX_ITEMS)
        val hrOut = hr.filter { it.epochMs in start..end && it.bpm in 20..250 }
            .sortedBy { it.epochMs }
            .take(MatchRecordValidator.MAX_ITEMS)
        return MatchRecord(
            id = input.id,
            app = input.app,
            appVersion = input.appVersion,
            startEpochMs = start,
            endEpochMs = end,
            endReason = input.endReason,
            settings = RecordSettings(ks.halfLen, ks.numPeriods, ks.etLen, ks.knockoutAtKickoff, ks.scoreOn, ks.position),
            periods = periods,
            totals = totals(periods, input, end - start),
            score = if (ks.scoreOn) input.score ?: TeamScore(0, 0) else null,
            shootout = shootout,
            route = routeOut,
            hr = hrOut,
        )
    }

    /**
     * Totals: Playing Time and Sideline summed over the Periods, distance summed, average HR
     * weighted by each Period's Playing Time, maxima over the Periods; elapsed and calories
     * from the read model.
     */
    private fun totals(periods: List<RecordPeriod>, input: Input, spanMs: Long): RecordTotals {
        val dist = periods.mapNotNull { it.distanceM }
        val withHr = periods.filter { it.avgHr != null }
        val weight = withHr.sumOf { it.playingMs }
        val avgHr = when {
            withHr.isEmpty() -> null
            weight == 0L -> (withHr.sumOf { it.avgHr!!.toLong() }.toDouble() / withHr.size).roundToLong().toInt()
            else -> (withHr.sumOf { it.avgHr!!.toLong() * it.playingMs }.toDouble() / weight).roundToLong().toInt()
        }
        return RecordTotals(
            playingMs = periods.sumOf { it.playingMs },
            sidelineMs = periods.sumOf { it.sidelineMs },
            elapsedMs = (input.elapsedMs ?: spanMs).coerceAtLeast(0L),
            distanceM = if (dist.isEmpty()) null else dist.sum().inRange(0.0, 50_000.0),
            avgHr = avgHr.inRange(20, 250),
            maxHr = periods.mapNotNull { it.maxHr }.maxOrNull(),
            maxSpeedMps = periods.mapNotNull { it.maxSpeedMps }.maxOrNull(),
            calories = input.lastMetrics.calories?.toDouble().inRange(0.0, 10_000.0),
        )
    }

    /**
     * Wear route speed fallback (docs/match-record.md `route` items): the point's own speed;
     * else the `SPEED` sample within 2 s when [speedSamples] is offered; else the speed from
     * this and the previous fix when both are ≤ 50 m accuracy and at most 5 s apart; else null.
     * A non-finite or out-of-range speed (outside 0..15 m/s) becomes null.
     */
    fun fillSpeeds(points: List<RoutePoint>, speedSamples: List<SpeedSample>?): List<RoutePoint> {
        val out = ArrayList<RoutePoint>(points.size)
        var prev: RoutePoint? = null
        for (p in points) {
            val own = p.speedMps.valid()
            val speed = own
                ?: speedSamples?.let { nearestSpeed(it, p.epochMs) }
                ?: prev?.let { computed(it, p) }
            out.add(p.copy(speedMps = speed))
            prev = p
        }
        return out
    }

    private fun nearestSpeed(samples: List<SpeedSample>, t: Long): Double? =
        samples.filter { kotlin.math.abs(it.epochMs - t) <= 2000 && it.mps.valid() != null }
            .minByOrNull { kotlin.math.abs(it.epochMs - t) }?.mps

    private fun computed(a: RoutePoint, b: RoutePoint): Double? {
        val dt = b.epochMs - a.epochMs
        if (dt <= 0 || dt > 5000) return null
        val accA = a.accuracyM ?: return null
        val accB = b.accuracyM ?: return null
        if (accA > 50.0 || accB > 50.0) return null
        return (haversineM(a.lat, a.lon, b.lat, b.lon) / (dt / 1000.0)).valid()
    }

    internal fun haversineM(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val r = 6_371_008.8
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dp = p2 - p1
        val dl = Math.toRadians(lon2 - lon1)
        val h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(sqrt(h.coerceIn(0.0, 1.0)))
    }

    private fun Double?.valid(): Double? = this?.takeIf { it.isFinite() && it in 0.0..15.0 }

    private fun Double?.inRange(lo: Double, hi: Double): Double? = this?.takeIf { it.isFinite() && it in lo..hi }

    private fun Int?.inRange(lo: Int, hi: Int): Int? = this?.takeIf { it in lo..hi }
}
