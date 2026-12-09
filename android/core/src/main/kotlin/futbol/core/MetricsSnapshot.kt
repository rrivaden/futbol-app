package futbol.core

/** GPS fix quality shown before kickoff (Garmin `PreMatchView.gpsStatus`). */
enum class GpsQuality { NONE, WEAK, OK }

/**
 * Plain nullable activity values (Garmin `MetricsSnapshot`). A missing platform reading gives
 * null; a snapshot of a null Activity.Info has every nullable field null and [gps] NONE (the
 * Garmin null quality maps to NONE).
 */
// shortcut: Double instead of Float, vectors compare within 0.001
data class MetricsSnapshot(
    /** Platform active duration (ms); diagnostic only. */
    val timerTimeMs: Long? = null,
    /** Wall-clock time since the first start() of the Match (ms), pauses included; null before kickoff. */
    val elapsedTimeMs: Long? = null,
    val distanceM: Double? = null,
    val hr: Int? = null,
    val avgHr: Int? = null,
    val maxHr: Int? = null,
    val speedMps: Double? = null,
    val maxSpeedMps: Double? = null,
    val calories: Int? = null,
    val gps: GpsQuality = GpsQuality.NONE,
    val hrSensorOk: Boolean? = null,
)
