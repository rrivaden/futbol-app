package futbol.core.fit

/**
 * Neutral model of a decoded FIT activity (design "Garmin FIT import" step 2). The Companion copies
 * the messages decoded by the platform FIT SDK into it; the Core never sees SDK types. Every field
 * is nullable because a FIT field may be missing. Times are raw FIT seconds (since 1989-12-31
 * 00:00 UTC), positions raw semicircles. Developer field values are keyed by [DevKey].
 */
data class FitActivity(
    val fileId: FileId,
    val sessions: List<FitSession>,
    val laps: List<FitLap>,
    val records: List<FitRecord>,
    val developerDataIds: List<DevDataId>,
    val fieldDescriptions: List<FieldDescription>,
) {
    /** `file_id`; [type] 4 is activity. */
    data class FileId(
        val type: Int?,
        val manufacturer: Long?,
        val product: Long?,
        val serialNumber: Long?,
        val timeCreated: Long?,
    )

    /** A developer field: developer data index and field definition number. */
    data class DevKey(val devIndex: Int, val fieldNumber: Int)

    data class DevDataId(val index: Int, val applicationId: String?, val applicationVersion: Long?)

    data class FieldDescription(val devIndex: Int, val fieldNumber: Int, val name: String?)
}

data class FitSession(
    val startTime: Long?,
    val totalElapsedTimeS: Double?,
    val totalDistanceM: Double? = null,
    val avgHr: Int? = null,
    val maxHr: Int? = null,
    val enhancedMaxSpeedMps: Double? = null,
    val totalCalories: Double? = null,
    val dev: Map<FitActivity.DevKey, Long> = emptyMap(),
)

data class FitLap(
    val startTime: Long?,
    val totalTimerTimeS: Double? = null,
    val dev: Map<FitActivity.DevKey, Long> = emptyMap(),
)

data class FitRecord(
    val timestamp: Long?,
    val latSemicircles: Int? = null,
    val lonSemicircles: Int? = null,
    val distanceM: Double? = null,
    val heartRate: Int? = null,
    val enhancedSpeedMps: Double? = null,
    val gpsAccuracyM: Double? = null,
)
