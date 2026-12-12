package futbol.wear.perm

import android.Manifest

/**
 * Every combination of the four logical permissions of design "Permissions, foreground-service
 * type and data types": ACTIVITY_RECOGNITION, the heart-rate permission of the SDK level
 * (BODY_SENSORS on API 35, READ_HEART_RATE on API 36), ACCESS_FINE_LOCATION and
 * ACCESS_COARSE_LOCATION, including none, at API 35 and 36 (32 cases).
 */
data class Combo(val sdk: Int, val ar: Boolean, val hr: Boolean, val fine: Boolean, val coarse: Boolean) {
    val granted: Granted
        get() = Granted(
            sdk,
            buildSet {
                if (ar) add(Manifest.permission.ACTIVITY_RECOGNITION)
                if (hr) add(if (sdk >= 36) READ_HEART_RATE else Manifest.permission.BODY_SENSORS)
                if (fine) add(Manifest.permission.ACCESS_FINE_LOCATION)
                if (coarse) add(Manifest.permission.ACCESS_COARSE_LOCATION)
            },
        )
}

val SDKS = listOf(35, 36)

val ALL_COMBOS: List<Combo> = SDKS.flatMap { sdk ->
    (0 until 16).map { m -> Combo(sdk, m and 1 != 0, m and 2 != 0, m and 4 != 0, m and 8 != 0) }
}
