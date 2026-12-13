package futbol.phone
import android.app.Application
import futbol.core.Logger
import futbol.phone.health.HealthConnectWriter
import futbol.phone.health.HealthWriteQueue
import futbol.phone.health.HealthWriteScope
import futbol.phone.health.NoopHealthWriteQueue
import futbol.phone.health.RealHealthPort
import futbol.phone.store.FileStoreIo
import futbol.phone.store.MatchStore
import java.io.File
import kotlinx.coroutines.CoroutineScope
/**
 * Process-wide objects of the Android_Companion (plan D1, D2): the [MatchStore] over
 * `filesDir/matches/` and the [healthWriteScope] in which Health Connect calls run (never on main).
 */
class PhoneApp : Application() {
    val log: Logger = AndroidLogger
    val store: MatchStore by lazy { MatchStore(FileStoreIo(File(filesDir, MatchStore.DIR)), log) }
    val healthWriteScope: CoroutineScope = HealthWriteScope.create()
    /** The Health Connect writer (task 6.3); its client is created on the first write. */
    val healthWriter: HealthConnectWriter by lazy { HealthConnectWriter(RealHealthPort(this), store, healthWriteScope, log) }
    /** Where the listener hands stored Matches; the writer from [onCreate] on. */
    @Volatile var healthWriteQueue: HealthWriteQueue = NoopHealthWriteQueue

    override fun onCreate() {
        super.onCreate()
        healthWriteQueue = healthWriter
    }
}
