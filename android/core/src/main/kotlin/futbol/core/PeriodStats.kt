package futbol.core

/**
 * Per-Period stats (Garmin `PeriodStats.mc`). Produced only by [PeriodStatsAccumulator].
 * Missing data is null, never zero (Req 5.5, 5.6). Mutable like the Garmin class: the
 * controller sets [stoppageMs] on the open Period's live copy.
 */
data class PeriodStats(
    /** 1..4, never null. */
    var period: Int,
    /** Match Clock at end, includes stoppage. */
    var durationMs: Long = 0L,
    /** 0 if none. */
    var stoppageMs: Long = 0L,
    /** Time On pitch in this Period, <= [durationMs]. */
    var playingMs: Long = 0L,
    /** Time on the Sideline in this Period. */
    var sidelineMs: Long = 0L,
    /** Null: no distance data, or playingMs == 0. */
    var distanceM: Double? = null,
    /** Null: no HR sample while On pitch. */
    var avgHr: Int? = null,
    var maxHr: Int? = null,
    var maxSpeedMps: Double? = null,
)
