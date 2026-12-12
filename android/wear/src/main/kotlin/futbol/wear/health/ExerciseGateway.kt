package futbol.wear.health

import androidx.health.services.client.data.Availability
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.DataTypeAvailability
import androidx.health.services.client.data.ExerciseState
import androidx.health.services.client.data.ExerciseUpdate
import androidx.health.services.client.data.LocationAccuracy
import androidx.health.services.client.data.LocationAvailability
import java.time.Instant

/** One location fix: `bootMs` is elapsedRealtime of the fix, `accuracyM` null when unknown. */
data class LocationFix(
    val bootMs: Long,
    val epochMs: Long,
    val lat: Double,
    val lon: Double,
    val accuracyM: Double?,
)

/**
 * Plain copy of one Health Services `ExerciseUpdate` (only what [HsMetrics] and [RouteGate]
 * use), so both are tested with plain values. Raw, unvalidated values.
 */
data class HsUpdate(
    val hrSamples: List<Double> = emptyList(),
    /** `HEART_RATE_BPM_STATS` average/max when the capability set offers them. */
    val hrAvg: Double? = null,
    val hrMax: Double? = null,
    val distanceTotalM: Double? = null,
    val caloriesTotal: Double? = null,
    /** `SPEED` samples (m/s) and `SPEED_STATS` max when offered. */
    val speedSamples: List<Double> = emptyList(),
    val speedMax: Double? = null,
    /** `LOCATION` samples in time order. */
    val fixes: List<LocationFix> = emptyList(),
    /** `activeDurationCheckpoint`: active duration at wall time [checkpointEpochMs]. */
    val activeDurationMs: Long? = null,
    val checkpointEpochMs: Long? = null,
    /** Exercise state is ACTIVE (active duration grows after the checkpoint). */
    val active: Boolean = false,
)

/** Health Services availability mapped to plain values. */
enum class LocationState { OK, WEAK, NONE }
enum class HrState { AVAILABLE, UNAVAILABLE, UNKNOWN }

/** Exercise ownership from `getCurrentExerciseInfoAsync` (StartGate, recovery). */
enum class Tracked { OWNED, OTHER_APP, NONE }

/**
 * Thin, fakeable wrapper over `ExerciseClient` (phase 5 plan section 1 row 5.2); the release
 * implementation is [HealthServicesGateway]. Completion callbacks run on the main executor.
 */
interface ExerciseGateway {
    /** Called (main thread) when the exercise reaches an ended state. */
    var onEnded: ((endReason: Int) -> Unit)?
    suspend fun soccerCapabilities(): Set<DataType<*, *>>
    suspend fun trackedStatus(): Tracked
    fun configure(types: Set<DataType<*, *>>, gps: Boolean)
    fun start(done: (Throwable?) -> Unit)
    fun pause(done: (Throwable?) -> Unit)
    fun resume(done: (Throwable?) -> Unit)
    fun markLap(done: (Throwable?) -> Unit)
    fun end(done: (Throwable?) -> Unit)
    /** Recovery (task 5.9): register the update callback for an exercise this app already owns. */
    fun attach() {}
}

/** Converts Health Services values to the plain types above. */
object HsUpdates {
    fun location(a: Availability): LocationState? = when (a) {
        LocationAvailability.ACQUIRED_TETHERED, LocationAvailability.ACQUIRED_UNTETHERED -> LocationState.OK
        LocationAvailability.ACQUIRING -> LocationState.WEAK
        is LocationAvailability -> LocationState.NONE
        else -> null
    }

    fun hr(a: Availability): HrState? = when (a) {
        DataTypeAvailability.AVAILABLE -> HrState.AVAILABLE
        DataTypeAvailability.UNAVAILABLE, DataTypeAvailability.UNAVAILABLE_DEVICE_OFF_BODY -> HrState.UNAVAILABLE
        is DataTypeAvailability -> HrState.UNKNOWN
        else -> null
    }

    /** [bootInstant] = wall time of boot, so `timeDurationFromBoot` gives the fix's epoch ms. */
    fun from(u: ExerciseUpdate, bootInstant: Instant): HsUpdate {
        val m = u.latestMetrics
        val hrStats = m.getData(DataType.HEART_RATE_BPM_STATS)
        val speedStats = m.getData(DataType.SPEED_STATS)
        val fixes = m.getData(DataType.LOCATION).map { p ->
            LocationFix(
                bootMs = p.timeDurationFromBoot.toMillis(),
                epochMs = p.getTimeInstant(bootInstant).toEpochMilli(),
                lat = p.value.latitude,
                lon = p.value.longitude,
                accuracyM = (p.accuracy as? LocationAccuracy)?.horizontalPositionErrorMeters,
            )
        }.sortedBy { it.bootMs }
        val cp = u.activeDurationCheckpoint
        return HsUpdate(
            hrSamples = m.getData(DataType.HEART_RATE_BPM).sortedBy { it.timeDurationFromBoot }.map { it.value },
            hrAvg = hrStats?.average,
            hrMax = hrStats?.max,
            distanceTotalM = m.getData(DataType.DISTANCE_TOTAL)?.total,
            caloriesTotal = m.getData(DataType.CALORIES_TOTAL)?.total,
            speedSamples = m.getData(DataType.SPEED).sortedBy { it.timeDurationFromBoot }.map { it.value },
            speedMax = speedStats?.max,
            fixes = fixes,
            activeDurationMs = cp?.activeDuration?.toMillis(),
            checkpointEpochMs = cp?.time?.toEpochMilli(),
            active = u.exerciseStateInfo.state == ExerciseState.ACTIVE,
        )
    }
}
