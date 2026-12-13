package futbol.phone
import android.app.Application
import futbol.core.Logger
import futbol.phone.health.HealthWriteQueue
import futbol.phone.health.NoopHealthWriteQueue
import futbol.phone.store.FileStoreIo
import futbol.phone.store.MatchStore
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
/**
 * Process-wide objects of the Android_Companion (plan D1, D2): the [MatchStore] over
 * `filesDir/matches/` and the [healthWriteScope] in which Health Connect calls run (never on main).
 */
class PhoneApp : Application() {
    val log: Logger = AndroidLogger
    val store: MatchStore by lazy { MatchStore(FileStoreIo(File(filesDir, MatchStore.DIR)), log) }
    val healthWriteScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    /** Replaced by the Health Connect writer in task 6.3. */
    @Volatile var healthWriteQueue: HealthWriteQueue = NoopHealthWriteQueue
}
