package futbol.phone.health

import androidx.activity.result.contract.ActivityResultContract
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord

/**
 * The six `WRITE_*` permissions the Health Connect write needs (design "Requires" list; S8: write
 * only, no `READ_*`). The check is all or nothing (plan D5, finding 14c).
 */
object HealthPermissions {
    val REQUIRED: Set<String> = linkedSetOf(
        HealthPermission.getWritePermission(ExerciseSessionRecord::class),
        HealthPermission.PERMISSION_WRITE_EXERCISE_ROUTE,
        HealthPermission.getWritePermission(HeartRateRecord::class),
        HealthPermission.getWritePermission(SpeedRecord::class),
        HealthPermission.getWritePermission(DistanceRecord::class),
        HealthPermission.getWritePermission(TotalCaloriesBurnedRecord::class),
    )

    /** Required permissions not in [granted], in [REQUIRED] order (the status row names them). */
    fun missing(granted: Set<String>): List<String> = REQUIRED.filter { it !in granted }

    /** Launch with [REQUIRED]; the result is the granted set. */
    fun requestContract(): ActivityResultContract<Set<String>, Set<String>> =
        PermissionController.createRequestPermissionResultContract()
}
