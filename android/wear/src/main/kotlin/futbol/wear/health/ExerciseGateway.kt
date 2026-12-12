package futbol.wear.health

import android.content.Context
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.health.services.client.ExerciseClient
import androidx.health.services.client.ExerciseUpdateCallback
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.Availability
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.DataTypeAvailability
import androidx.health.services.client.data.DeltaDataType
import androidx.health.services.client.data.ExerciseCapabilities
import androidx.health.services.client.data.ExerciseConfig
import androidx.health.services.client.data.ExerciseInfo
import androidx.health.services.client.data.ExerciseLapSummary
import androidx.health.services.client.data.ExerciseState
import androidx.health.services.client.data.ExerciseType
import androidx.health.services.client.data.ExerciseUpdate
import androidx.health.services.client.data.LocationAccuracy
import androidx.health.services.client.data.LocationAvailability
import androidx.health.services.client.data.WarmUpConfig
import com.google.common.util.concurrent.ListenableFuture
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

/** Receives copied updates on the main thread. */
interface HsListener {
    fun onUpdate(update: HsUpdate)
    fun onLocation(state: LocationState) {}
    fun onHr(state: HrState) {}
    /** Exercise reached an ended state (HsRecorder maps it to onRecorderLost unless it ended it). */
    fun onEnded(endReason: Int) {}
}

/**
 * Thin, fakeable wrapper over `ExerciseClient` (phase 5 plan §1 row 5.2). The future-returning
 * calls mirror the client one to one for `HsRecorder`/`StartGate` (task 5.3); [setListener]
 * registers one update callback on the main executor and converts each update with [HsUpdates].
 */
interface ExerciseGateway {
    fun getCapabilities(): ListenableFuture<ExerciseCapabilities>
    fun getCurrentExerciseInfo(): ListenableFuture<ExerciseInfo>
    fun start(config: ExerciseConfig): ListenableFuture<Void>
    fun pause(): ListenableFuture<Void>
    fun resume(): ListenableFuture<Void>
    fun markLap(): ListenableFuture<Void>
    fun end(): ListenableFuture<Void>
    /** PreMatch sensor warm-up (`prepareExerciseAsync`) for the GPS/HR status. */
    fun prepare(gps: Boolean, hr: Boolean): ListenableFuture<Void>
    /** Null clears the callback. */
    fun setListener(listener: HsListener?)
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

/** The release [ExerciseGateway]. */
class HealthServicesGateway(private val context: Context) : ExerciseGateway {
    private val client: ExerciseClient by lazy { HealthServices.getClient(context).exerciseClient }
    private var callback: ExerciseUpdateCallback? = null

    override fun getCapabilities() = client.getCapabilitiesAsync()
    override fun getCurrentExerciseInfo() = client.getCurrentExerciseInfoAsync()
    override fun start(config: ExerciseConfig) = client.startExerciseAsync(config)
    override fun pause() = client.pauseExerciseAsync()
    override fun resume() = client.resumeExerciseAsync()
    override fun markLap() = client.markLapAsync()
    override fun end() = client.endExerciseAsync()

    override fun prepare(gps: Boolean, hr: Boolean): ListenableFuture<Void> {
        val types = buildSet<DeltaDataType<*, *>> {
            if (gps) add(DataType.LOCATION)
            if (hr) add(DataType.HEART_RATE_BPM)
        }
        return client.prepareExerciseAsync(WarmUpConfig(ExerciseType.SOCCER, types))
    }

    override fun setListener(listener: HsListener?) {
        callback?.let { client.clearUpdateCallbackAsync(it) }
        callback = null
        if (listener == null) return
        val cb = object : ExerciseUpdateCallback {
            override fun onExerciseUpdateReceived(update: ExerciseUpdate) {
                val boot = Instant.ofEpochMilli(System.currentTimeMillis() - SystemClock.elapsedRealtime())
                listener.onUpdate(HsUpdates.from(update, boot))
                val state = update.exerciseStateInfo.state
                if (state.isEnded) listener.onEnded(update.exerciseStateInfo.endReason)
            }
            override fun onLapSummaryReceived(lapSummary: ExerciseLapSummary) = Unit
            override fun onRegistered() = Unit
            override fun onRegistrationFailed(throwable: Throwable) = Unit
            override fun onAvailabilityChanged(dataType: DataType<*, *>, availability: Availability) {
                HsUpdates.location(availability)?.let { listener.onLocation(it); return }
                HsUpdates.hr(availability)?.let { listener.onHr(it) }
            }
        }
        callback = cb
        client.setUpdateCallback(ContextCompat.getMainExecutor(context), cb)
    }
}
