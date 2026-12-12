package futbol.wear
import android.content.Context
import androidx.health.services.client.data.DataType
import futbol.core.Logger
import futbol.wear.health.ExerciseGateway
import futbol.wear.health.HealthServicesGateway
import futbol.wear.health.Tracked
import futbol.wear.perm.DataTypes
import futbol.wear.perm.Granted
import futbol.wear.perm.ServiceTypes
import futbol.wear.platform.AndroidLogger
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.cancellation.CancellationException
/** Why the PreMatch Start was refused (design "Start gate"); each has its own toast. */
enum class StartBlock { PERMISSIONS, OTHER_WORKOUT }
/**
 * What the last [StartGate.check] learned, read by `HsRecorder.create()` (design `HsRecorder`
 * row: "uses the capabilities and permission set cached by the last `StartGate.check()`").
 * [supported] is null when the capability check threw or timed out, so `create()` returns false
 * ("Can't start"). One per process: the activity's gate and the service's recorder share it.
 */
class GateCache {
    @Volatile var supported: Set<DataType<*, *>>? = null
    @Volatile var granted: Granted? = null
    companion object {
        val shared = GateCache()
    }
}
/**
 * Platform Start gate the PreMatch UI awaits before MatchService.startMatch() (design "Start
 * gate"). Order: PERMISSIONS (empty `ServiceTypes.forGranted`, or empty `DataTypes.forConfig`
 * over the SOCCER capabilities, which are cached for `create()`), then OTHER_WORKOUT when
 * `getCurrentExerciseInfoAsync` reports another app's exercise. A Health Services call that
 * throws or takes longer than [timeoutMs] logs W and passes that check.
 *
 * With no [gateway] (the 5.1 tests) only the service-type check runs.
 */
open class StartGate(
    private val granted: () -> Granted,
    private val gateway: ExerciseGateway?,
    private val cache: GateCache = GateCache(),
    private val log: Logger? = null,
    private val timeoutMs: Long = TIMEOUT_MS,
) {
    constructor(granted: () -> Granted) : this(granted, null)
    /** Null when the Match may start. */
    open suspend fun check(): StartBlock? {
        val g = granted()
        cache.granted = g
        if (ServiceTypes.forGranted(g) == 0) return StartBlock.PERMISSIONS
        val gw = gateway ?: return null
        val supported = guarded("capabilities") { gw.soccerCapabilities() }
        cache.supported = supported
        if (supported != null && DataTypes.forConfig(supported, g).isEmpty()) return StartBlock.PERMISSIONS
        val tracked = guarded("current exercise") { gw.trackedStatus() }
        if (tracked == Tracked.OTHER_APP) return StartBlock.OTHER_WORKOUT
        return null
    }
    /** [block] result, or null after W when it throws or exceeds [timeoutMs]. */
    private suspend fun <T> guarded(what: String, block: suspend () -> T): T? = try {
        withTimeout(timeoutMs) { block() }
    } catch (e: TimeoutCancellationException) {
        log?.w(TAG, "$what check timed out, passing")
        null
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        log?.w(TAG, "$what check failed (${e.javaClass.simpleName}), passing")
        null
    }
    companion object {
        private const val TAG = "StartGate"
        const val TIMEOUT_MS = 5_000L
        /** The gate MainActivity uses. */
        fun forContext(context: Context): StartGate = StartGate(
            granted = { Granted.of(context) },
            gateway = HealthServicesGateway.of(context),
            cache = GateCache.shared,
            log = AndroidLogger,
        )
    }
}
