package futbol.wear.recovery

import futbol.core.JournalPort
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.TimeSource
import futbol.wear.health.Tracked
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout

/** The Health Services side of recovery; null in port sets without an exercise (tests, demo). */
interface ExerciseRecovery {
    /** `getCurrentExerciseInfoAsync` mapped to [Tracked]. */
    suspend fun tracked(): Tracked
    /** Our exercise is still running: register the update callback and mark the recorder as owning it. */
    fun adopt()
    /** Ends an exercise this app owns that no Match uses (orphan); fire-and-forget. */
    fun endOrphan()
}

/**
 * Recovery of a journaled Match after process death (design "Match_Journal and recovery" and
 * "Recovery without a platform workout", phase 5 plan §2, findings 2-4). Order:
 *  1. `readAll()`: unreadable, or a first entry that is not the kickoff → E, journal discarded,
 *     PreMatch.
 *  2. The exercise query (5 s timeout); a throw or timeout counts as no exercise (W). Owned →
 *     [ExerciseRecovery.adopt] before the replay, so the replay's reconciliation reaches an
 *     owning recorder and an open route gate.
 *  3. `restore(entries, now)` on main. Without an owned exercise the live adapters are cache-only
 *     (RouteGate stays closed, `updateFacts` only caches).
 *  4. Owned → nothing else (no create/start). Otherwise `endRecovered()` (STOPPED, or LOST after a
 *     `recorderLost` entry) and the Match_Record into the Outbox as `held` under
 *     `MatchIds.fromKickoff`. Save promotes it, Discard deletes it (HsRecorder).
 *
 * The journal is cleared only after the `held` write (`endRecovered(clearJournal = false)`): a
 * kill in between replays the same journal, rebuilds the same id and rewrites the same `held` file.
 *
 * [recovered] is the one-shot "Match recovered" counter the UI's EventLog consumes.
 */
class RecoveryCoordinator(
    private val journal: JournalPort,
    private val controller: MatchController,
    private val exercise: ExerciseRecovery?,
    private val outbox: Outbox,
    private val record: (id: String) -> ByteArray?,
    private val time: TimeSource,
    private val log: Logger,
    private val timeoutMs: Long = TIMEOUT_MS,
) {
    enum class Outcome { NOTHING, DISCARDED, OWNED, ENDED }

    val recovered = RecoveredEvent()

    suspend fun recover(): Outcome {
        val entries = journal.readAll()
        if (entries == null) return discard("journal unreadable, discarded")
        if (entries.isEmpty()) return Outcome.NOTHING
        val first = entries[0]
        if (first.op != "button" || first.settings == null || first.epochMs == null) {
            return discard("journal does not start with the kickoff, discarded")
        }
        val owned = query() == Tracked.OWNED
        if (owned) exercise?.adopt()
        if (controller.getState() != MatchState.Id.PRE_MATCH || !controller.restore(entries, time.nowMs())) {
            if (owned) exercise?.endOrphan()
            return discard("journal could not be replayed, discarded")
        }
        recovered.raise()
        if (owned) {
            log.i(TAG, "recovered ${entries.size} entries with the running exercise")
            return Outcome.OWNED
        }
        controller.endRecovered(clearJournal = false)
        val id = MatchIds.fromKickoff(controller.kickoffEpochMs() ?: first.epochMs!!)
        val bytes = record(id)
        if (bytes == null || !outbox.write(id, bytes, OutboxState.HELD)) {
            // Journal kept: the next recovery rebuilds the Match; Save/Discard clear it.
            log.w(TAG, "recovered Match: held copy not written, journal kept")
        } else {
            journal.clear()
        }
        log.i(TAG, "recovered ${entries.size} entries without an exercise: ${controller.endReason()}")
        return Outcome.ENDED
    }

    /**
     * Service start with no journal and no Match in progress: `held` records are promoted to
     * `pending` (data is never dropped), and an exercise we own is ended. [idle] is checked again
     * after the query, so a Match started meanwhile keeps its exercise.
     */
    suspend fun cleanOrphans(idle: () -> Boolean) {
        for (id in outbox.held()) {
            if (outbox.promote(id)) log.w(TAG, "orphan held record promoted to pending")
        }
        if (exercise == null) return
        if (query() == Tracked.OWNED && idle()) {
            log.w(TAG, "orphan exercise ended")
            exercise.endOrphan()
        }
    }

    private fun discard(msg: String): Outcome {
        log.e(TAG, msg)
        journal.clear()
        return Outcome.DISCARDED
    }

    private suspend fun query(): Tracked {
        val ex = exercise ?: return Tracked.NONE
        return try {
            withTimeout(timeoutMs) { ex.tracked() }
        } catch (e: TimeoutCancellationException) {
            log.w(TAG, "exercise query timed out, treated as no exercise")
            Tracked.NONE
        } catch (e: CancellationException) {
            throw e
        } catch (t: Throwable) {
            log.w(TAG, "exercise query failed (${t.javaClass.simpleName}), treated as no exercise")
            Tracked.NONE
        }
    }

    companion object {
        private const val TAG = "Recovery"
        const val TIMEOUT_MS = 5_000L
    }
}

/** `:wear` one-shot "Match recovered" counter (the Core emits no such event), consumed like OverlayEvents. */
class RecoveredEvent {
    var count: Int = 0
        private set
    fun raise() { count++ }
}
