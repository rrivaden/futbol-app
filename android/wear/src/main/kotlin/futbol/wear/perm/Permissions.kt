package futbol.wear.perm

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.health.services.client.data.DataType

// Permission rules of design "Permissions, foreground-service type and data types (Wear OS)",
// from the table spike S4 recorded on Wear OS 7 / API 37 (the API 33-35 rules are the real-watch
// checklist). Pure functions over a granted snapshot, so the JVM tests cover every combination.

/** The granular heart-rate permission (API 36+); not in Manifest.permission for every compileSdk. */
const val READ_HEART_RATE = "android.permission.health.READ_HEART_RATE"

/** API level at which heart rate moves from BODY_SENSORS to READ_HEART_RATE. */
const val HR_GRANULAR_SDK = 36

/** Granted runtime permissions plus the SDK level the rules depend on. */
data class Granted(val sdk: Int, val perms: Set<String>) {
    fun has(p: String): Boolean = p in perms

    /** The logical heart-rate permission for this SDK level (a granted BODY_SENSORS on 36+ does not count). */
    val heartRate: Boolean
        get() = if (sdk >= HR_GRANULAR_SDK) has(READ_HEART_RATE) else has(Manifest.permission.BODY_SENSORS)

    val activityRecognition: Boolean get() = has(Manifest.permission.ACTIVITY_RECOGNITION)
    val fineLocation: Boolean get() = has(Manifest.permission.ACCESS_FINE_LOCATION)
    val anyLocation: Boolean get() = fineLocation || has(Manifest.permission.ACCESS_COARSE_LOCATION)

    companion object {
        /** Snapshot of the permissions in [Permissions.ALL] that are granted now. */
        fun of(context: Context, sdk: Int = Build.VERSION.SDK_INT): Granted = Granted(
            sdk,
            Permissions.ALL.filter {
                ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
            }.toSet(),
        )
    }
}

object Permissions {
    /** Every runtime permission the Wear_App may hold. */
    val ALL: List<String> = listOf(
        Manifest.permission.BODY_SENSORS,
        READ_HEART_RATE,
        Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION,
        Manifest.permission.ACCESS_COARSE_LOCATION,
        Manifest.permission.POST_NOTIFICATIONS,
    )

    /**
     * The runtime request made on the first PreMatch and from the "Permissions needed" toast:
     * the heart-rate permission of this SDK level, activity recognition, FINE together with
     * COARSE (FINE alone is ignored at targetSdk 31+) and POST_NOTIFICATIONS (API 33+, which is
     * every Wear_App device; it only enables the "Match recovered" notification).
     */
    fun requestList(sdk: Int): List<String> = listOf(
        if (sdk >= HR_GRANULAR_SDK) READ_HEART_RATE else Manifest.permission.BODY_SENSORS,
        Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION,
        Manifest.permission.ACCESS_COARSE_LOCATION,
        Manifest.permission.POST_NOTIFICATIONS,
    )

    /** The permissions the Start gate looks at; POST_NOTIFICATIONS never blocks a Match. */
    fun gatePermissions(sdk: Int): List<String> = requestList(sdk) - Manifest.permission.POST_NOTIFICATIONS
}

object ServiceTypes {
    /**
     * Foreground-service type mask for [g]: HEALTH with activity recognition or the logical HR
     * permission, LOCATION with FINE or COARSE (the platform accepts either). 0 means the Start
     * gate returns PERMISSIONS and no startForeground is made.
     */
    fun forGranted(g: Granted): Int {
        var t = 0
        if (g.activityRecognition || g.heartRate) t = t or ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
        if (g.anyLocation) t = t or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        return t
    }
}

object DataTypes {
    /** Health Services data types the Wear_App asks for, when the SOCCER capabilities offer them. */
    val WANTED: Set<DataType<*, *>> = setOf(
        DataType.HEART_RATE_BPM,
        DataType.HEART_RATE_BPM_STATS,
        DataType.LOCATION,
        DataType.DISTANCE_TOTAL,
        DataType.CALORIES_TOTAL,
        DataType.SPEED,
        DataType.SPEED_STATS,
    )

    private fun permitted(t: DataType<*, *>, g: Granted): Boolean = when (t) {
        DataType.HEART_RATE_BPM, DataType.HEART_RATE_BPM_STATS -> g.heartRate
        // COARSE alone is not enough: approximate fixes fail the 50 m accuracy rule.
        DataType.LOCATION -> g.fineLocation
        DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL,
        DataType.SPEED, DataType.SPEED_STATS -> g.activityRecognition
        else -> false
    }

    /** `supported ∩ WANTED ∩ permitted`; empty means the Start gate returns PERMISSIONS. */
    fun forConfig(supported: Set<DataType<*, *>>, g: Granted): Set<DataType<*, *>> =
        supported.filter { it in WANTED && permitted(it, g) }.toSet()

    /** `ExerciseConfig.setIsGpsEnabled`: FINE location and LOCATION in the configured types. */
    fun gpsEnabled(types: Set<DataType<*, *>>, g: Granted): Boolean = g.fineLocation && DataType.LOCATION in types
}
