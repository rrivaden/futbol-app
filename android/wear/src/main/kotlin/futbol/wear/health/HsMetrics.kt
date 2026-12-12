package futbol.wear.health

import futbol.core.GpsQuality
import futbol.core.Logger
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.TimeSource
import futbol.wear.platform.MainThread
import kotlin.math.roundToInt

/**
 * [MetricsPort] over Health Services updates (phase 5 plan §3, design "Wear_App adapters").
 * The gateway listener feeds [onUpdate], [onLocation] and [onHr] on the main thread; [read]
 * returns the cached snapshot.
 *
 * - Validation: HR 20–250, speed 0–15 m/s, distance ≥ 0 and non-decreasing (a decrease keeps
 *   the previous value), calories ≥ 0; failures become null (distance: previous) and log D.
 * - `elapsedTimeMs` = now − first [markStarted] of the Match (Summary/Save pauses included);
 *   `timerTimeMs` = Health Services active duration (diagnostic).
 * - Average/max HR from `HEART_RATE_BPM_STATS` when offered, else running accumulators over
 *   validated samples.
 * - Speed: `SPEED`/`SPEED_STATS` when [configure] says the capability set offers them,
 *   otherwise [SpeedFallback] over LOCATION fixes; max speed from the same accepted samples.
 */
class HsMetrics(private val time: TimeSource, private val log: Logger) : MetricsPort {
    private var nativeSpeed = false
    private var startedAtMs: Long? = null
    private var hr: Int? = null
    private var statsAvg: Int? = null
    private var statsMax: Int? = null
    private var hrSum = 0L
    private var hrCount = 0
    private var hrPeak: Int? = null
    private var distanceM: Double? = null
    private var calories: Int? = null
    private var speed: Double? = null
    private var maxSpeed: Double? = null
    private var activeMs: Long? = null
    private var checkpointEpochMs: Long? = null
    private var active = false
    private var gps = GpsQuality.NONE
    private var hrOk: Boolean? = null
    private val fallback = SpeedFallback()

    /** Called by HsRecorder.create with the configured types; clears the previous Match. */
    fun configure(nativeSpeed: Boolean) {
        MainThread.check("HsMetrics.configure")
        reset()
        this.nativeSpeed = nativeSpeed
    }

    /** First successful `start()` of the Match sets the elapsed-time origin; later calls keep it. */
    fun markStarted() {
        MainThread.check("HsMetrics.markStarted")
        if (startedAtMs == null) startedAtMs = time.nowMs()
    }

    /** Recovery: the origin restored from the journal (monotonic ms). */
    fun restoreStartedAt(nowMsAtStart: Long) { startedAtMs = nowMsAtStart }

    fun reset() {
        startedAtMs = null; hr = null; statsAvg = null; statsMax = null
        hrSum = 0; hrCount = 0; hrPeak = null; distanceM = null; calories = null
        speed = null; maxSpeed = null; activeMs = null; checkpointEpochMs = null; active = false
        fallback.reset()
    }

    fun onUpdate(u: HsUpdate) {
        MainThread.check("HsMetrics.onUpdate")
        for (s in u.hrSamples) {
            val v = Valid.hr(s)
            if (v == null) { log.d(TAG, "hr $s rejected"); hr = null; continue }
            hr = v; hrOk = true
            hrSum += v; hrCount++
            hrPeak = maxOf(hrPeak ?: v, v)
        }
        u.hrAvg?.let { a -> Valid.hr(a).also { if (it == null) log.d(TAG, "hr avg $a rejected") }?.let { statsAvg = it } }
        u.hrMax?.let { a -> Valid.hr(a).also { if (it == null) log.d(TAG, "hr max $a rejected") }?.let { statsMax = it } }
        u.distanceTotalM?.let { d ->
            val prev = distanceM
            when {
                !d.isFinite() || d < 0 -> log.d(TAG, "distance $d rejected")
                prev != null && d < prev -> log.d(TAG, "distance $d < $prev kept previous")
                else -> distanceM = d
            }
        }
        u.caloriesTotal?.let { c ->
            if (!c.isFinite() || c < 0) { log.d(TAG, "calories $c rejected"); calories = null } else calories = c.roundToInt()
        }
        if (nativeSpeed) {
            for (s in u.speedSamples) {
                val v = Valid.speed(s)
                if (v == null) log.d(TAG, "speed $s rejected")
                speed = v
                if (v != null && u.speedMax == null) maxSpeed = maxOf(maxSpeed ?: v, v)
            }
            u.speedMax?.let { m -> Valid.speed(m)?.let { maxSpeed = it } ?: log.d(TAG, "speed max $m rejected") }
        } else {
            for (f in u.fixes) {
                val v = fallback.offer(f)
                speed = v
                if (v != null) maxSpeed = maxOf(maxSpeed ?: v, v)
            }
        }
        if (u.activeDurationMs != null) {
            activeMs = u.activeDurationMs
            checkpointEpochMs = u.checkpointEpochMs
        }
        active = u.active
    }

    fun onLocation(state: LocationState) {
        gps = when (state) { LocationState.OK -> GpsQuality.OK; LocationState.WEAK -> GpsQuality.WEAK; LocationState.NONE -> GpsQuality.NONE }
    }

    fun onHr(state: HrState) {
        hrOk = when (state) { HrState.AVAILABLE -> true; HrState.UNAVAILABLE -> false; HrState.UNKNOWN -> null }
        if (state != HrState.AVAILABLE) hr = null
    }

    override fun read(): MetricsSnapshot {
        MainThread.check("MetricsPort.read")
        val now = time.nowMs()
        val timer = activeMs?.let { d ->
            val cp = checkpointEpochMs
            if (active && cp != null) d + maxOf(0L, time.epochMs() - cp) else d
        }
        val ownAvg = if (hrCount > 0) ((hrSum * 2 + hrCount) / (hrCount * 2)).toInt() else null
        return MetricsSnapshot(
            timerTimeMs = timer,
            elapsedTimeMs = startedAtMs?.let { now - it },
            distanceM = distanceM,
            hr = hr,
            avgHr = statsAvg ?: ownAvg,
            maxHr = statsMax ?: hrPeak,
            speedMps = speed,
            maxSpeedMps = maxSpeed,
            calories = calories,
            gps = gps,
            hrSensorOk = hrOk,
        )
    }

    private companion object { const val TAG = "HsMetrics" }
}
