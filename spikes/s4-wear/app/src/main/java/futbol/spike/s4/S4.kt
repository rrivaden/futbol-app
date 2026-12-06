package futbol.spike.s4

import android.os.SystemClock
import android.util.Log
import androidx.health.services.client.data.DataType
import java.util.concurrent.ConcurrentHashMap

/**
 * Shared state of the spike app process. The instrumented test runs in the same process and
 * reads it. Only data type names and times are kept: no heart rate value or coordinate is
 * stored or logged.
 */
object S4 {
    const val TAG = "S4"
    /** API 36+ granular heart rate permission (replaces BODY_SENSORS for apps targeting 36). */
    const val READ_HEART_RATE = "android.permission.health.READ_HEART_RATE"

    /** The five data types the S4 pass condition names, plus the stats types the Wear_App uses. */
    val TARGET_TYPES: List<DataType<*, *>> = listOf(
        DataType.HEART_RATE_BPM,
        DataType.HEART_RATE_BPM_STATS,
        DataType.LOCATION,
        DataType.SPEED,
        DataType.SPEED_STATS,
        DataType.DISTANCE_TOTAL,
        DataType.CALORIES_TOTAL,
    )

    /** The five types of the pass condition. */
    val REQUIRED_TYPES: List<DataType<*, *>> = listOf(
        DataType.HEART_RATE_BPM,
        DataType.LOCATION,
        DataType.SPEED,
        DataType.DISTANCE_TOTAL,
        DataType.CALORIES_TOTAL,
    )

    /**
     * Unique label per target type. Health Services gives a sample type and its stats type the
     * same name (HEART_RATE_BPM and HEART_RATE_BPM_STATS are both "HeartRate"), so labels are
     * looked up by identity.
     */
    private val LABELS: List<Pair<DataType<*, *>, String>> = listOf(
        DataType.HEART_RATE_BPM to "HEART_RATE_BPM",
        DataType.HEART_RATE_BPM_STATS to "HEART_RATE_BPM_STATS",
        DataType.LOCATION to "LOCATION",
        DataType.SPEED to "SPEED",
        DataType.SPEED_STATS to "SPEED_STATS",
        DataType.DISTANCE_TOTAL to "DISTANCE_TOTAL",
        DataType.CALORIES_TOTAL to "CALORIES_TOTAL",
    )
    fun label(t: DataType<*, *>): String = LABELS.firstOrNull { it.first === t }?.second ?: t.name
    /** Label of a received data point by the list it came in (sample, statistical, cumulative). */
    fun sampleLabel(name: String) = when (name) {
        DataType.HEART_RATE_BPM.name -> "HEART_RATE_BPM"
        DataType.LOCATION.name -> "LOCATION"
        DataType.SPEED.name -> "SPEED"
        else -> "$name(sample)"
    }
    fun statsLabel(name: String) = when (name) {
        DataType.HEART_RATE_BPM_STATS.name -> "HEART_RATE_BPM_STATS"
        DataType.SPEED_STATS.name -> "SPEED_STATS"
        else -> "$name(stats)"
    }
    fun totalLabel(name: String) = when (name) {
        DataType.DISTANCE_TOTAL.name -> "DISTANCE_TOTAL"
        DataType.CALORIES_TOTAL.name -> "CALORIES_TOTAL"
        else -> "$name(total)"
    }
    @Volatile var exerciseStartedAt: Long = 0L
    @Volatile var configuredTypes: Set<String> = emptySet()
    @Volatile var exerciseStartError: String? = null
    @Volatile var stem1Count: Int = 0
    @Volatile var otherKeys: String = ""

    /** Data type name -> ms after exerciseStartedAt when the first data point of the type arrived. */
    val firstArrivalMs = ConcurrentHashMap<String, Long>()

    fun noteArrival(type: String) {
        if (firstArrivalMs.putIfAbsent(type, SystemClock.elapsedRealtime() - exerciseStartedAt) == null) {
            Log.i(TAG, "first data point type=$type after_ms=${firstArrivalMs[type]}")
        }
    }

    fun result(key: String, value: Any?) {
        Log.i(TAG, "RESULT $key=$value")
    }

    fun brief(t: Throwable): String {
        val root = generateSequence(t) { it.cause }.last()
        val msg = (root.message ?: "").replace(Regex("\\s+"), " ").take(160)
        return "${root.javaClass.simpleName}${if (msg.isEmpty()) "" else ": $msg"}"
    }
}
