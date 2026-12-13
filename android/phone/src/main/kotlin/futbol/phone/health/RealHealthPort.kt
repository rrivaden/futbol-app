package futbol.phone.health

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.Record

/** The Health Connect calls [HealthConnectWriter] makes; a fake backs the JVM tests (plan D5). */
interface HealthPort {
    /** [HealthConnectClient.getSdkStatus]; only [HealthConnectClient.SDK_AVAILABLE] allows a write. */
    fun sdkStatus(): Int
    suspend fun grantedPermissions(): Set<String>
    /** One atomic batch; client record ids make a repeat an upsert (S8). */
    suspend fun insertRecords(records: List<Record>)
}

/** [HealthPort] over [HealthConnectClient]. The client is created only when the SDK is available. */
class RealHealthPort(context: Context) : HealthPort {
    private val appContext = context.applicationContext
    private val client by lazy { HealthConnectClient.getOrCreate(appContext) }

    override fun sdkStatus(): Int = HealthConnectClient.getSdkStatus(appContext)

    override suspend fun grantedPermissions(): Set<String> = client.permissionController.getGrantedPermissions()

    override suspend fun insertRecords(records: List<Record>) {
        client.insertRecords(records)
    }
}
