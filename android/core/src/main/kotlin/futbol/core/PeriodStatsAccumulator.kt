package futbol.core

/**
 * Per-Period stats accumulator (port of Garmin `PeriodStatsAccumulator.mc`). The only producer
 * of [PeriodStats], and where "Playing Time <= Match Clock" and "null, not zero" are enforced.
 *
 * Lifecycle per Period: beginPeriod -> sample* -> endPeriod. reopen() after the last endPeriod
 * continues the same record: baselines and HR/speed accumulators are kept and the next
 * endPeriod replaces that record.
 *
 * Playing Time and Sideline time come from a pitch and a sideline stopwatch (two [MatchClock]s,
 * one Match long) that follow the state through setPhase(). The on-pitch odometer sums device
 * distance over On pitch stretches only.
 */
class PeriodStatsAccumulator(time: TimeSource) {
    companion object {
        const val MAX_RECORDS = 4
    }
    /**
     * The HR and speed accumulators of the last Period (journaled with its close, so a Period
     * reopened after recovery merges its earlier samples as live). Maxima are the raw sample
     * maxima, which can be non-null where the record's are null (playingMs 0).
     */
    data class Samples(
        val hrSum: Long = 0L,
        val hrCount: Int = 0,
        val maxHr: Int? = null,
        val maxSpeedMps: Double? = null,
    )

    private val records = ArrayList<PeriodStats>()
    private var open = false
    private var reopened = false // open Period is the last record
    private var period = 0
    private val pitch = MatchClock(time) // runs exactly while On pitch (PLAYING)
    private val side = MatchClock(time) // runs exactly while on the Sideline (PAUSED)
    private var distAcc = 0.0 // distance over closed On pitch stretches
    private var distFrom: Double? = null // device distance at the last On pitch start
    private var basePlay = 0L
    private var baseSide = 0L
    private var baseDist = 0.0
    private var hrSum = 0L
    private var hrCount = 0
    private var maxHr: Int? = null
    private var maxSpeedMps: Double? = null

    /**
     * Follows the Match state (idempotent): onPitch = PLAYING, sideline = PAUSED. On a rising
     * On pitch edge the pitch stopwatch starts and the odometer segment opens at m.distanceM;
     * on a falling edge the segment is added (when both ends are known) and the stopwatch stops.
     */
    fun setPhase(onPitch: Boolean, sideline: Boolean, m: MetricsSnapshot) {
        if (onPitch && !pitch.isRunning()) {
            pitch.start()
            distFrom = m.distanceM
        } else if (!onPitch && pitch.isRunning()) {
            val d = m.distanceM
            val f = distFrom
            if (d != null && f != null) {
                distAcc += d - f
            }
            distFrom = null
            pitch.stop()
        }
        if (sideline) side.start() else side.stop()
    }

    /** True while the pitch stopwatch runs. */
    fun onPitch(): Boolean = pitch.isRunning()

    /** Starts Period n and takes the baselines. At most [MAX_RECORDS] records; later calls are ignored. */
    fun beginPeriod(n: Int, m: MetricsSnapshot) {
        if (records.size >= MAX_RECORDS) {
            open = false
            return
        }
        period = n
        basePlay = pitch.valueMs()
        baseSide = side.valueMs()
        baseDist = pitchDist(m)
        hrSum = 0L
        hrCount = 0
        maxHr = null
        maxSpeedMps = null
        open = true
        reopened = false
    }

    /** Accumulates HR and speed. Ignored while not On pitch, while no Period is open, and per null value. */
    fun sample(m: MetricsSnapshot, timerRunning: Boolean) {
        if (!open || !timerRunning) return
        val hr = m.hr
        if (hr != null) {
            hrSum += hr
            hrCount += 1
            val mx = maxHr
            if (mx == null || hr > mx) maxHr = hr
        }
        val sp = m.speedMps
        if (sp != null) {
            val ms = maxSpeedMps
            if (ms == null || sp > ms) maxSpeedMps = sp
        }
    }

    /** Continue the last record. No-op if a Period is open or none exists. */
    fun reopen() {
        if (!open && records.size > 0) {
            open = true
            reopened = true
        }
    }

    /** Closes the open Period and stores its record (replacing it after reopen()). */
    fun endPeriod(m: MetricsSnapshot, clockMs: Long, halfLenMin: Int): PeriodStats {
        if (!open) return lastOrEmpty()
        val s = build(m, clockMs)
        val stop = clockMs - halfLenMin * 60000L
        s.stoppageMs = if (stop > 0) stop else 0L
        if (reopened) {
            records[records.size - 1] = s
        } else {
            records.add(s)
        }
        open = false
        reopened = false
        return s
    }

    /** Live stats of the open Period (stoppageMs 0); otherwise the last closed record or an empty one. */
    fun current(m: MetricsSnapshot, clockMs: Long): PeriodStats {
        if (!open) return lastOrEmpty()
        return build(m, clockMs)
    }

    /** The current HR and speed accumulators (those of the last Period while none is open). */
    fun samples(): Samples = Samples(hrSum, hrCount, maxHr, maxSpeedMps)
    /**
     * Journal replay: replaces the last closed record with [s] (a copy) when it is for the same
     * Period and no Period is open, so finished Periods are restored exactly (HR is sampled on
     * ticks, which are not journaled). With [samples] (journals written before they were added
     * have none) the HR and speed accumulators are set too, so reopen() continues them as live.
     * Returns false otherwise.
     */
    fun restoreLastRecord(s: PeriodStats, samples: Samples? = null): Boolean {
        val n = records.size
        if (open || n == 0 || records[n - 1].period != s.period) return false
        records[n - 1] = s.copy()
        if (samples != null) {
            hrSum = samples.hrSum
            hrCount = samples.hrCount
            maxHr = samples.maxHr
            maxSpeedMps = samples.maxSpeedMps
        }
        return true
    }

    /** Closed records, oldest first, size <= [MAX_RECORDS]. */
    fun records(): List<PeriodStats> = records

    fun isOpen(): Boolean = open

    private fun lastOrEmpty(): PeriodStats =
        if (records.size > 0) records[records.size - 1] else PeriodStats(period)

    private fun pitchDist(m: MetricsSnapshot): Double {
        val d = m.distanceM
        val f = distFrom
        if (pitch.isRunning() && d != null && f != null) return distAcc + (d - f)
        return distAcc
    }

    private fun build(m: MetricsSnapshot, clockMs: Long): PeriodStats {
        val s = PeriodStats(period)
        val clock = if (clockMs > 0) clockMs else 0L
        s.durationMs = clock
        var played = pitch.valueMs() - basePlay
        if (played < 0) played = 0
        if (played > clock) played = clock
        s.playingMs = played
        val sd = side.valueMs() - baseSide
        s.sidelineMs = if (sd > 0) sd else 0L
        // All physical stats are null when nothing was played (Req 5.6).
        if (played == 0L) return s
        if (m.distanceM != null) s.distanceM = pitchDist(m) - baseDist
        if (hrCount > 0) {
            // round(hrSum / hrCount) in integer arithmetic (HR values are positive).
            s.avgHr = ((2 * hrSum + hrCount) / (2L * hrCount)).toInt()
        }
        s.maxHr = maxHr
        s.maxSpeedMps = maxSpeedMps
        return s
    }
}
