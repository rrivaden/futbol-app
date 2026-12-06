package futbol.spike.s4

import android.content.Intent
import android.os.SystemClock
import androidx.concurrent.futures.await
import androidx.health.connect.client.HealthConnectClient
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.ExerciseType
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.FixMethodOrder
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.MethodSorters

/**
 * With every permission granted: Health Connect status on the watch, SOCCER capabilities,
 * synthetic data arrival per type within 30 s, and KEYCODE_STEM_1 reaching the activity.
 * Records only type names and times (never HR values or coordinates).
 */
@RunWith(AndroidJUnit4::class)
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class S4DataTest {
    private val instr = InstrumentationRegistry.getInstrumentation()
    private val ctx = instr.targetContext

    @Test
    fun t1_environment() = runBlocking {
        val status = HealthConnectClient.getSdkStatus(ctx)
        val name = when (status) {
            HealthConnectClient.SDK_AVAILABLE -> "SDK_AVAILABLE"
            HealthConnectClient.SDK_UNAVAILABLE -> "SDK_UNAVAILABLE"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED"
            else -> "OTHER"
        }
        S4.result("hc.sdk_status", "$name($status)")
        S4.result("hc.framework_service", if (ctx.getSystemService("healthconnect") != null) "present" else "absent")
        if (status == HealthConnectClient.SDK_AVAILABLE) {
            val r = try {
                HealthConnectClient.getOrCreate(ctx).permissionController.getGrantedPermissions()
                "ok"
            } catch (t: Throwable) {
                "error ${S4.brief(t)}"
            }
            S4.result("hc.client_getGrantedPermissions", r)
        }
        try {
            val caps = HealthServices.getClient(ctx).exerciseClient.getCapabilitiesAsync().await()
            S4.result("hs.soccer_supported", ExerciseType.SOCCER in caps.supportedExerciseTypes)
            val types = caps.getExerciseTypeCapabilities(ExerciseType.SOCCER).supportedDataTypes
            S4.result("hs.soccer_data_types", types.map { "${it.name}:${it.javaClass.simpleName.removeSuffix("DataType")}" }.sorted().joinToString(","))
        } catch (t: Throwable) {
            S4.result("hs.capabilities", "error ${S4.brief(t)}")
        }
    }

    @Test
    fun t2_syntheticDataAndStem1() {
        val scenario = ActivityScenario.launch(MainActivity::class.java)
        try {
            // Wait for the service to start the exercise.
            var until = SystemClock.elapsedRealtime() + 20_000
            while (S4.exerciseStartedAt == 0L && S4.exerciseStartError == null && SystemClock.elapsedRealtime() < until) {
                SystemClock.sleep(200)
            }
            S4.result("data.exercise_start", S4.exerciseStartError?.let { "error $it" } ?: if (S4.exerciseStartedAt != 0L) "ok" else "timeout")
            S4.result("data.configured_types", S4.configuredTypes.sorted().joinToString(","))
            if (S4.exerciseStartedAt != 0L) {
                // Up to 60 s, so late types are told apart from missing ones; the pass limit is 30 s.
                until = S4.exerciseStartedAt + 60_000
                while (SystemClock.elapsedRealtime() < until &&
                    !S4.TARGET_TYPES.all { S4.firstArrivalMs.containsKey(S4.label(it)) || S4.label(it) !in S4.configuredTypes }
                ) SystemClock.sleep(250)
                for (t in S4.TARGET_TYPES) {
                    val ms = S4.firstArrivalMs[S4.label(t)]
                    S4.result("data.${S4.label(t)}", when {
                        S4.label(t) !in S4.configuredTypes -> "not_configured"
                        ms == null -> "missing"
                        else -> "first_after_ms_$ms"
                    })
                }
                val all5 = S4.REQUIRED_TYPES.all { (S4.firstArrivalMs[S4.label(it)] ?: Long.MAX_VALUE) <= 30_000 }
                S4.result("data.all5_within_30s", if (all5) "yes" else "no")
                // Required types SOCCER does not support on this image (the design's fallback
                // computes them in the adapter), and whether every supported one arrived in 30 s.
                val (sup, unsup) = S4.REQUIRED_TYPES.partition { S4.label(it) in S4.configuredTypes }
                S4.result("data.required_unsupported", if (unsup.isEmpty()) "none" else unsup.joinToString(",") { S4.label(it) })
                val allSup = sup.all { (S4.firstArrivalMs[S4.label(it)] ?: Long.MAX_VALUE) <= 30_000 }
                S4.result("data.all_supported_within_30s", if (allSup) "yes" else "no")
            }
            // Hardware key: the activity is in front.
            val before = S4.stem1Count
            android.os.ParcelFileDescriptor.AutoCloseInputStream(
                instr.uiAutomation.executeShellCommand("input keyevent KEYCODE_STEM_1")
            ).use { it.readBytes() }
            until = SystemClock.elapsedRealtime() + 5_000
            while (S4.stem1Count == before && SystemClock.elapsedRealtime() < until) SystemClock.sleep(100)
            S4.result("key.stem1_reached_activity", if (S4.stem1Count > before) "yes" else "no")
            if (S4.otherKeys.isNotEmpty()) S4.result("key.other_keys", S4.otherKeys.trim())
        } finally {
            ctx.startService(Intent(ctx, ExerciseService::class.java).setAction(ExerciseService.ACTION_STOP))
            SystemClock.sleep(3_000)
            scenario.close()
        }
    }
}
