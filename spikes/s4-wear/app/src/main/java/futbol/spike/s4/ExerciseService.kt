package futbol.spike.s4

import android.Manifest
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.concurrent.futures.await
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.health.services.client.ExerciseUpdateCallback
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.Availability
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.ExerciseConfig
import androidx.health.services.client.data.ExerciseLapSummary
import androidx.health.services.client.data.ExerciseTrackedStatus
import androidx.health.services.client.data.ExerciseType
import androidx.health.services.client.data.ExerciseUpdate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Foreground service that owns the SOCCER exercise, as the Wear_App's MatchService does.
 * Always returns START_STICKY. A null-intent start is a system restart after process death:
 * it logs "restarted by system", tries startForeground with type health only (design
 * "Restart after process death") and records the outcome as S4 RESULT lines.
 */
class ExerciseService : Service() {
    companion object {
        const val ACTION_START = "futbol.spike.s4.START"
        const val ACTION_STOP = "futbol.spike.s4.STOP"
        private const val CHANNEL = "s4"
        private const val NOTIFICATION_ID = 4
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val exerciseClient by lazy { HealthServices.getClient(this).exerciseClient }
    private var started = false
    private var restartedAt = 0L
    private var restartDataLogged = false

    private val callback = object : ExerciseUpdateCallback {
        override fun onExerciseUpdateReceived(update: ExerciseUpdate) {
            val m = update.latestMetrics
            val types = (m.sampleDataPoints.map { S4.sampleLabel(it.dataType.name) } +
                m.intervalDataPoints.map { it.dataType.name + "(interval)" } +
                m.cumulativeDataPoints.map { S4.totalLabel(it.dataType.name) } +
                m.statisticalDataPoints.map { S4.statsLabel(it.dataType.name) }).toSet()
            types.forEach { S4.noteArrival(it) }
            if (restartedAt != 0L && !restartDataLogged && types.isNotEmpty()) {
                restartDataLogged = true
                S4.result("restart.first_data_after_ms", SystemClock.elapsedRealtime() - restartedAt)
                S4.result("restart.first_data_types", types.sorted().joinToString(","))
            }
        }

        override fun onLapSummaryReceived(lapSummary: ExerciseLapSummary) = Unit
        override fun onRegistered() { Log.i(S4.TAG, "update callback registered") }
        override fun onRegistrationFailed(throwable: Throwable) {
            Log.w(S4.TAG, "update callback registration failed: ${S4.brief(throwable)}")
        }
        override fun onAvailabilityChanged(dataType: DataType<*, *>, availability: Availability) {
            Log.i(S4.TAG, "availability ${dataType.name}=$availability")
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "S4 exercise", NotificationManager.IMPORTANCE_LOW)
        )
    }

    private fun granted(p: String) = ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    private fun notification(): Notification =
        Notification.Builder(this, CHANNEL)
            .setContentTitle("S4 exercise")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setOngoing(true)
            .build()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when {
            intent == null -> onSystemRestart()
            intent.action == ACTION_STOP -> stopExercise()
            intent.action == ACTION_START -> startExercise()
        }
        return START_STICKY
    }

    private fun startExercise() {
        var type = 0
        if (granted(Manifest.permission.BODY_SENSORS) || granted(S4.READ_HEART_RATE) ||
            granted(Manifest.permission.ACTIVITY_RECOGNITION)
        ) {
            type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
        }
        if (granted(Manifest.permission.ACCESS_FINE_LOCATION)) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), type)
            Log.i(S4.TAG, "startForeground ok type=$type")
        } catch (t: Throwable) {
            S4.exerciseStartError = "startForeground: ${S4.brief(t)}"
            Log.w(S4.TAG, "startForeground failed: ${S4.brief(t)}")
            stopSelf()
            return
        }
        if (started) return
        started = true
        scope.launch {
            try {
                val info = exerciseClient.getCurrentExerciseInfoAsync().await()
                if (info.exerciseTrackedStatus == ExerciseTrackedStatus.OWNED_EXERCISE_IN_PROGRESS) {
                    Log.i(S4.TAG, "ending a leftover exercise first")
                    exerciseClient.endExerciseAsync().await()
                }
                val supported = exerciseClient.getCapabilitiesAsync().await()
                    .getExerciseTypeCapabilities(ExerciseType.SOCCER).supportedDataTypes
                val types = S4.TARGET_TYPES.filter { it in supported }.toSet()
                S4.configuredTypes = types.map { S4.label(it) }.toSet()
                exerciseClient.setUpdateCallback(ContextCompat.getMainExecutor(this@ExerciseService), callback)
                val config = ExerciseConfig.builder(ExerciseType.SOCCER)
                    .setDataTypes(types)
                    .setIsAutoPauseAndResumeEnabled(false)
                    .setIsGpsEnabled(DataType.LOCATION in types && granted(Manifest.permission.ACCESS_FINE_LOCATION))
                    .build()
                S4.firstArrivalMs.clear()
                S4.exerciseStartedAt = SystemClock.elapsedRealtime()
                exerciseClient.startExerciseAsync(config).await()
                Log.i(S4.TAG, "exercise started pid=${Process.myPid()} types=${S4.configuredTypes.sorted()}")
            } catch (t: Throwable) {
                S4.exerciseStartError = S4.brief(t)
                Log.w(S4.TAG, "exercise start failed: ${S4.brief(t)}")
            }
        }
    }

    private fun onSystemRestart() {
        restartedAt = SystemClock.elapsedRealtime()
        Log.i(S4.TAG, "restarted by system pid=${Process.myPid()}")
        S4.result("restart.null_intent", "yes")
        S4.result("restart.pid", Process.myPid())
        val outcome = try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH)
            "ok"
        } catch (e: ForegroundServiceStartNotAllowedException) {
            "threw ForegroundServiceStartNotAllowedException: ${S4.brief(e)}"
        } catch (t: Throwable) {
            "threw ${t.javaClass.name}: ${S4.brief(t)}"
        }
        S4.result("restart.startForeground_health", outcome)
        scope.launch {
            try {
                val info = exerciseClient.getCurrentExerciseInfoAsync().await()
                S4.result("restart.exercise_status", trackedStatus(info.exerciseTrackedStatus))
                exerciseClient.setUpdateCallback(ContextCompat.getMainExecutor(this@ExerciseService), callback)
                started = true
            } catch (t: Throwable) {
                S4.result("restart.exercise_status", "error ${S4.brief(t)}")
            }
        }
    }

    private fun stopExercise() {
        scope.launch {
            try {
                exerciseClient.endExerciseAsync().await()
                Log.i(S4.TAG, "exercise ended")
            } catch (t: Throwable) {
                Log.w(S4.TAG, "end failed: ${S4.brief(t)}")
            }
            try { exerciseClient.clearUpdateCallbackAsync(callback).await() } catch (_: Throwable) {}
            started = false
            ServiceCompat.stopForeground(this@ExerciseService, ServiceCompat.STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}

fun trackedStatus(s: Int): String = when (s) {
    ExerciseTrackedStatus.OWNED_EXERCISE_IN_PROGRESS -> "OWNED_EXERCISE_IN_PROGRESS"
    ExerciseTrackedStatus.OTHER_APP_IN_PROGRESS -> "OTHER_APP_IN_PROGRESS"
    ExerciseTrackedStatus.NO_EXERCISE_IN_PROGRESS -> "NO_EXERCISE_IN_PROGRESS"
    else -> "UNKNOWN($s)"
}
