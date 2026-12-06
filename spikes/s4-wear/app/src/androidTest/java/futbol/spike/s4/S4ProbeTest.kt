package futbol.spike.s4

import android.content.Intent
import android.os.SystemClock
import androidx.concurrent.futures.await
import androidx.test.core.app.ActivityScenario
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.ExerciseConfig
import androidx.health.services.client.data.ExerciseTrackedStatus
import androidx.health.services.client.data.ExerciseType
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Permission probe. run-s4.sh grants one permission set (instrumentation argument `s4set`:
 * none, body, hr, activity or location), then this test starts a SOCCER exercise with one data
 * type at a time and records whether Health Services accepts it. The table of accepted types
 * per set is the permission each type needs (design "Permissions, foreground-service type and
 * data types", input to DataTypes.forConfig).
 */
@RunWith(AndroidJUnit4::class)
class S4ProbeTest {
    private val ctx = InstrumentationRegistry.getInstrumentation().targetContext
    private val client = HealthServices.getClient(ctx).exerciseClient
    private val set = InstrumentationRegistry.getArguments().getString("s4set") ?: "unknown"

    /**
     * Argument `s4fg=true`: the probe runs with MainActivity in front (started with noexercise),
     * as the Wear_App starts its exercise. Without it the app has no visible activity, and the
     * while-in-use location permission is not effective (run 20261203-185244-aeb81276).
     */
    @Test
    fun probe() {
        val fg = InstrumentationRegistry.getArguments().getString("s4fg") == "true"
        S4.result("probe.$set.foreground", if (fg) "yes" else "no")
        if (!fg) return probeTypes()
        val scenario = ActivityScenario.launch<MainActivity>(
            Intent(ctx, MainActivity::class.java).putExtra("noexercise", true)
        )
        try {
            SystemClock.sleep(1_500)
            probeTypes()
        } finally {
            scenario.close()
        }
    }
    private fun probeTypes() = runBlocking {
        // What the app actually holds under this set (a grant may also grant group siblings).
        val held = listOf(
            "android.permission.BODY_SENSORS", S4.READ_HEART_RATE,
            "android.permission.ACTIVITY_RECOGNITION", "android.permission.ACCESS_FINE_LOCATION",
        ).filter {
            ctx.checkSelfPermission(it) == android.content.pm.PackageManager.PERMISSION_GRANTED
        }.map { it.substringAfterLast('.') }
        S4.result("probe.$set.held", if (held.isEmpty()) "none" else held.joinToString(","))
        val supported = try {
            client.getCapabilitiesAsync().await().getExerciseTypeCapabilities(ExerciseType.SOCCER).supportedDataTypes
        } catch (t: Throwable) {
            S4.result("probe.$set.capabilities", "error ${S4.brief(t)}")
            return@runBlocking
        }
        endIfOwned()
        for (type in S4.TARGET_TYPES) {
            if (type !in supported) {
                S4.result("probe.$set.${S4.label(type)}", "unsupported")
                continue
            }
            val config = ExerciseConfig.builder(ExerciseType.SOCCER)
                .setDataTypes(setOf(type))
                .setIsAutoPauseAndResumeEnabled(false)
                .setIsGpsEnabled(type == DataType.LOCATION)
                .build()
            val outcome = try {
                withTimeout(15_000) { client.startExerciseAsync(config).await() }
                "accepted"
            } catch (t: Throwable) {
                "rejected ${S4.brief(t)}"
            }
            S4.result("probe.$set.${S4.label(type)}", outcome)
            endIfOwned()
        }
        // GPS flag alone, with no LOCATION type, under this set.
        val gpsOnly = try {
            withTimeout(15_000) {
                client.startExerciseAsync(
                    ExerciseConfig.builder(ExerciseType.SOCCER)
                        .setDataTypes(setOf(DataType.HEART_RATE_BPM).filter { it in supported }.toSet())
                        .setIsGpsEnabled(true).build()
                ).await()
            }
            "accepted"
        } catch (t: Throwable) {
            "rejected ${S4.brief(t)}"
        }
        S4.result("probe.$set.gps_flag_with_HEART_RATE_BPM", gpsOnly)
        endIfOwned()
    }

    private suspend fun endIfOwned() {
        try {
            if (client.getCurrentExerciseInfoAsync().await().exerciseTrackedStatus ==
                ExerciseTrackedStatus.OWNED_EXERCISE_IN_PROGRESS
            ) {
                withTimeout(15_000) { client.endExerciseAsync().await() }
            }
            val until = SystemClock.elapsedRealtime() + 15_000
            while (SystemClock.elapsedRealtime() < until &&
                client.getCurrentExerciseInfoAsync().await().exerciseTrackedStatus ==
                ExerciseTrackedStatus.OWNED_EXERCISE_IN_PROGRESS
            ) delay(250)
        } catch (_: Throwable) {
        }
    }
}
