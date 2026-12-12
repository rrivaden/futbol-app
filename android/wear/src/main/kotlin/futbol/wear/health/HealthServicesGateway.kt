package futbol.wear.health
import android.annotation.SuppressLint
import android.content.Context
import androidx.concurrent.futures.await
import androidx.core.content.ContextCompat
import androidx.health.services.client.ExerciseClient
import androidx.health.services.client.ExerciseUpdateCallback
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.Availability
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.ExerciseConfig
import androidx.health.services.client.data.ExerciseLapSummary
import androidx.health.services.client.data.ExerciseTrackedStatus
import androidx.health.services.client.data.ExerciseType
import androidx.health.services.client.data.ExerciseUpdate
import com.google.common.util.concurrent.ListenableFuture
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executor
/**
 * [ExerciseGateway] over the Health Services `ExerciseClient` (API use as in spike S4).
 * Callbacks and completions run on [executor] (the main executor in [of]).
 * [extraUpdates] and [extraAvailability] let `HsMetrics`/`RouteGate` see the same stream
 * (one update callback per client).
 */
class HealthServicesGateway(
    private val client: ExerciseClient,
    private val executor: Executor,
) : ExerciseGateway {
    @Volatile override var onEnded: ((endReason: Int) -> Unit)? = null
    @Volatile var extraUpdates: ((ExerciseUpdate) -> Unit)? = null
    @Volatile var extraAvailability: ((DataType<*, *>, Availability) -> Unit)? = null
    @Volatile private var config: ExerciseConfig? = null
    private val callback = object : ExerciseUpdateCallback {
        override fun onExerciseUpdateReceived(update: ExerciseUpdate) {
            extraUpdates?.invoke(update)
            val info = update.exerciseStateInfo
            if (info.state.isEnded) onEnded?.invoke(info.endReason)
        }
        override fun onLapSummaryReceived(lapSummary: ExerciseLapSummary) = Unit
        override fun onRegistered() = Unit
        override fun onRegistrationFailed(throwable: Throwable) = Unit
        override fun onAvailabilityChanged(dataType: DataType<*, *>, availability: Availability) {
            extraAvailability?.invoke(dataType, availability)
        }
    }
    /** `prepareExerciseAsync` and other calls not in [ExerciseGateway] (RouteGate warm-up). */
    val exerciseClient: ExerciseClient get() = client
    override suspend fun soccerCapabilities(): Set<DataType<*, *>> =
        client.getCapabilitiesAsync().await().getExerciseTypeCapabilities(ExerciseType.SOCCER).supportedDataTypes
    // The tracked-status constants are the documented values of ExerciseInfo but marked restricted.
    @SuppressLint("RestrictedApi")
    override suspend fun trackedStatus(): Tracked =
        when (client.getCurrentExerciseInfoAsync().await().exerciseTrackedStatus) {
            ExerciseTrackedStatus.OWNED_EXERCISE_IN_PROGRESS -> Tracked.OWNED
            ExerciseTrackedStatus.OTHER_APP_IN_PROGRESS -> Tracked.OTHER_APP
            else -> Tracked.NONE
        }
    override fun configure(types: Set<DataType<*, *>>, gps: Boolean) {
        config = ExerciseConfig.builder(ExerciseType.SOCCER)
            .setDataTypes(types)
            .setIsAutoPauseAndResumeEnabled(false)
            .setIsGpsEnabled(gps)
            .build()
    }
    override fun start(done: (Throwable?) -> Unit) {
        val c = config ?: return done(IllegalStateException("not configured"))
        client.setUpdateCallback(executor, callback)
        listen(client.startExerciseAsync(c), done)
    }
    override fun pause(done: (Throwable?) -> Unit) = listen(client.pauseExerciseAsync(), done)
    override fun resume(done: (Throwable?) -> Unit) = listen(client.resumeExerciseAsync(), done)
    override fun markLap(done: (Throwable?) -> Unit) = listen(client.markLapAsync(), done)
    override fun end(done: (Throwable?) -> Unit) = listen(client.endExerciseAsync(), done)
    override fun attach() = client.setUpdateCallback(executor, callback)
    private fun listen(f: ListenableFuture<*>, done: (Throwable?) -> Unit) {
        f.addListener({
            val err = try {
                f.get(); null
            } catch (e: ExecutionException) {
                e.cause ?: e
            } catch (t: Throwable) {
                t
            }
            done(err)
        }, executor)
    }
    companion object {
        @Volatile private var instance: HealthServicesGateway? = null
        /** One gateway per process, so the gate, the recorder and the metrics share one client. */
        fun of(context: Context): HealthServicesGateway = instance ?: synchronized(this) {
            instance ?: HealthServicesGateway(
                HealthServices.getClient(context.applicationContext).exerciseClient,
                ContextCompat.getMainExecutor(context.applicationContext),
            ).also { instance = it }
        }
    }
}
