package futbol.phone.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import futbol.core.record.MatchRecord
import futbol.phone.health.HealthMapper
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore

/** The Health Connect status of one stored Match as the list chip and the detail row show it. */
sealed interface HealthStatus {
    /** The write succeeded (`written`). */
    data object Written : HealthStatus

    /** The write is owed (`pending:new`, `pending:unavailable`, `pending:error:*`, or no state yet); Retry. */
    data object Pending : HealthStatus

    /** The write waits for the six write permissions (`pending:permission`); request button. */
    data object PermissionNeeded : HealthStatus

    /** Imports and Garmin records are never written (Health Connect already has them). */
    data object NotInHealthConnect : HealthStatus

    companion object {
        /** Pure mapping from the record and its `.health` state. */
        fun of(record: MatchRecord, state: String?): HealthStatus = when {
            !HealthMapper.shouldWrite(record) -> NotInHealthConnect
            state == HealthState.WRITTEN -> Written
            state == HealthState.PENDING_PERMISSION -> PermissionNeeded
            else -> Pending
        }
    }
}

/** The stored records, newest first, each with its [HealthStatus]; recomputed on every store change. */
@Composable
fun rememberMatchList(store: MatchStore): List<Pair<MatchRecord, HealthStatus>> {
    val changes by store.changes.collectAsStateWithLifecycle()
    return remember(store, changes) {
        store.records().sortedByDescending { it.startEpochMs }.map { it to HealthStatus.of(it, store.healthState(it.id)) }
    }
}

/** One stored record and its [HealthStatus], or null when [id] is not (or no longer) stored. */
@Composable
fun rememberMatch(store: MatchStore, id: String): Pair<MatchRecord, HealthStatus>? {
    val changes by store.changes.collectAsStateWithLifecycle()
    return remember(store, id, changes) {
        store.get(id)?.let { it to HealthStatus.of(it, store.healthState(id)) }
    }
}
