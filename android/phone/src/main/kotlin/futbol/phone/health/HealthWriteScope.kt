package futbol.phone.health

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

/** The process-wide scope of Health Connect calls (plan D1): `Dispatchers.IO`, never main. */
object HealthWriteScope {
    fun create(): CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
}
