package futbol.phone.health

import androidx.health.connect.client.HealthConnectClient
import futbol.core.Logger
import futbol.core.record.MatchRecord
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Writes stored synced Matches to Health Connect (phase 6 phone plan D5, D6) and keeps the state
 * in `<id>.health`:
 * - `pending:new` (intake, before the ack) or no file on a synced record: a write is owed;
 * - `pending:unavailable`: SDK status is not `SDK_AVAILABLE`;
 * - `pending:permission`: one of the six `WRITE_*` permissions is not granted (all or nothing);
 * - `pending:error:<ExceptionClass>`: the insert threw;
 * - `written`: the insert returned.
 *
 * [enqueue] (the listener, fire and forget) and [retryPending] (list screen on resume, the
 * permission result, Retry on the detail screen) run in [scope]; one [Mutex] makes the attempts
 * mutually exclusive, so an id is written at most once per owed write. Garmin records and imports
 * never get a state. Logs carry the id's first 8 chars and the state only (Requirement 15.4).
 */
class HealthConnectWriter(
    private val port: HealthPort,
    private val store: MatchStore,
    private val scope: CoroutineScope,
    private val log: Logger,
) : HealthWriteQueue {
    private val mutex = Mutex()

    override fun enqueue(id: String) {
        scope.launch { write(id) }
    }

    /** [retryPending] in [scope]; used from the UI. */
    fun retryPendingAsync(id: String? = null): Job = scope.launch { if (id == null) retryPending() else retryPending(id) }

    /** Every owed write, in id order, one after the other. */
    suspend fun retryPending() {
        for (record in store.records()) {
            if (isOwed(record)) write(record.id)
        }
    }

    /** The owed write of one Match (Retry on the detail screen). */
    suspend fun retryPending(id: String) = write(id)

    /** Required permissions that are not granted (empty when all are, or Health Connect is unavailable). */
    suspend fun missingPermissions(): List<String> {
        if (port.sdkStatus() != HealthConnectClient.SDK_AVAILABLE) return emptyList()
        return runCatching { HealthPermissions.missing(port.grantedPermissions()) }
            .getOrElse { if (it is CancellationException) throw it; HealthPermissions.REQUIRED.toList() }
    }

    /** One attempt for [id] if a write is owed; returns the new state, or null when nothing ran. */
    suspend fun write(id: String): String? = mutex.withLock {
        val record = store.get(id) ?: return@withLock null
        if (!isOwed(record)) return@withLock null
        val state = attempt(record)
        try {
            store.setHealthState(id, state)
        } catch (e: IOException) {
            log.e(TAG, "${id.take(8)}: state not saved (${e.javaClass.simpleName})")
        }
        log.i(TAG, "${id.take(8)}: $state")
        state
    }

    private fun isOwed(record: MatchRecord): Boolean {
        if (!HealthMapper.shouldWrite(record)) return false
        val s = store.healthState(record.id)
        return s == null || HealthState.isPending(s)
    }

    private suspend fun attempt(record: MatchRecord): String {
        try {
            if (port.sdkStatus() != HealthConnectClient.SDK_AVAILABLE) return HealthState.PENDING_UNAVAILABLE
            if (HealthPermissions.missing(port.grantedPermissions()).isNotEmpty()) return HealthState.PENDING_PERMISSION
            port.insertRecords(HealthMapper.map(record))
            return HealthState.WRITTEN
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // IOException, SecurityException, IllegalStateException, RemoteException, or a record
            // the Health Connect constructors reject (IllegalArgumentException).
            return HealthState.PENDING_ERROR + ":" + (e.javaClass.simpleName.ifEmpty { "Exception" })
        }
    }

    private companion object {
        const val TAG = "HealthWriter"
    }
}
