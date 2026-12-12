package futbol.core.fit

import futbol.core.fit.FitActivity.DevKey

/** Builders for hand-made Garmin_App [FitActivity] values (tasks 6.27, 6.28). */
internal object FitTestSupport {
    const val DEV = 0
    /** FIT seconds of 2024-11-08 12:26:40 UTC. */
    const val T0 = 1_100_000_000L

    fun dev(vararg p: Pair<Int, Long>): Map<DevKey, Long> = p.associate { DevKey(DEV, it.first) to it.second }

    val fileId = FitActivity.FileId(FitImportMapper.FILE_TYPE_ACTIVITY, 1, 4024, 3_456_789_012L, T0 - 5)

    val futbolDevData = listOf(FitActivity.DevDataId(DEV, FitImportMapper.GARMIN_APP_ID, 17))

    val futbolFields = listOf(
        FitActivity.FieldDescription(DEV, 0, "period"), FitActivity.FieldDescription(DEV, 1, "stoppage_time"),
        FitActivity.FieldDescription(DEV, 2, "half_length"), FitActivity.FieldDescription(DEV, 3, "num_periods"),
        FitActivity.FieldDescription(DEV, 4, "position"), FitActivity.FieldDescription(DEV, 10, "playing_time"),
    )

    /** One record every [stepS] seconds from [fromS] to [toS] (FIT seconds), moving north-east. */
    fun records(fromS: Long, toS: Long, stepS: Long = 60): List<FitRecord> =
        (0..(toS - fromS) / stepS).map { i ->
            FitRecord(
                timestamp = fromS + i * stepS,
                latSemicircles = 614_000_000 + i.toInt() * 100,
                lonSemicircles = -1_200_000 + i.toInt() * 150,
                distanceM = i * 100.0,
                heartRate = 140 + (i % 20).toInt(),
                enhancedSpeedMps = 3.0 + (i % 5) / 10.0,
                gpsAccuracyM = 5.0,
            )
        }

    fun activity(
        laps: List<FitLap>,
        sessionDev: Map<DevKey, Long>,
        records: List<FitRecord>,
        elapsedS: Double,
        fileId: FitActivity.FileId = this.fileId,
        devData: List<FitActivity.DevDataId> = futbolDevData,
        fields: List<FitActivity.FieldDescription> = futbolFields,
    ) = FitActivity(
        fileId = fileId,
        sessions = listOf(FitSession(T0, elapsedS, 9000.0, 150, 182, 7.4, 812.0, sessionDev)),
        laps = laps,
        records = records,
        developerDataIds = devData,
        fieldDescriptions = fields,
    )
}
