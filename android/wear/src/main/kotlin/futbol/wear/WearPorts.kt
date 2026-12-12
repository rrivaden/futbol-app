package futbol.wear

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import futbol.core.AlertPort
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MetricsPort
import futbol.core.RecorderPort
import futbol.core.TimeSource
import futbol.wear.journal.SampleLog
import futbol.wear.perm.Granted
import futbol.wear.recovery.ExerciseRecovery

/**
 * The port set MatchService hands to the MatchController (seam of phase 5 plan §1, finding 12).
 * Release uses [DefaultWearPortsFactory]; the debug manifest overlay of task 5.8 names a demo
 * factory instead, so no task after 5.1 edits MatchService to swap ports.
 */
interface WearPorts {
    val recorder: RecorderPort
    val metrics: MetricsPort
    val gps: GpsPort
    val alerts: AlertPort
    val time: TimeSource
    val store: KeyValueStore
    val journal: JournalPort
    val log: Logger
    /** Route and HR sample log of the Match in progress (task 5.9); null in port sets without one. */
    val samples: SampleLog? get() = null
    /** Health Services side of recovery (task 5.9); null in port sets without an exercise. */
    val exercise: ExerciseRecovery? get() = null
    /** PreMatch GPS/HR warm-up (`prepareExerciseAsync`) so their status shows before kickoff. */
    fun warmUp(granted: Granted) {}
}

/** Builds the ports; needs a public no-argument constructor (loaded by class name). */
interface WearPortsFactory {
    fun create(context: Context): WearPorts

    companion object {
        const val META_DATA_KEY = "futbol.wear.ports_factory"

        /** The factory named by MatchService's meta-data [META_DATA_KEY], else [DefaultWearPortsFactory]. */
        /** JVM tests only: replaces the manifest choice for the next services created. */
        @androidx.annotation.VisibleForTesting
        @Volatile var testOverride: WearPortsFactory? = null

        fun load(context: Context, service: Class<*>): WearPortsFactory {
            testOverride?.let { return it }
            val name = try {
                context.packageManager
                    .getServiceInfo(ComponentName(context, service), PackageManager.GET_META_DATA)
                    .metaData?.getString(META_DATA_KEY)
            } catch (_: PackageManager.NameNotFoundException) {
                null
            }
            if (name == null || name == DefaultWearPortsFactory::class.java.name) return DefaultWearPortsFactory()
            return Class.forName(name).getDeclaredConstructor().newInstance() as WearPortsFactory
        }
    }
}
