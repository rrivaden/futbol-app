package futbol.wear.hooks

import futbol.core.JournalPort

/**
 * Restart and recovery paths (design "Match_Journal and recovery", phase 5 plan §2).
 *
 * Task 5.9 part 1: the journal is now a file ([futbol.wear.journal.FileJournal]), so a null
 * intent (system restart of the START_STICKY service) reads it:
 *  - no journal (empty) → I "nothing to recover", stop;
 *  - unreadable journal → E, discard it (the Core would discard it in `restore`), stop;
 *  - a journal → I, kept on disk, stop. Part 2 replaces this branch with the RecoveryCoordinator
 *    (exercise query, `restore`, `endRecovered`, held outbox copy, reduced-type startForeground,
 *    "Match recovered" notification and toast, orphan cleanup).
 * MatchService has already logged I "restarted by system" before calling [onSystemRestart].
 */
class RecoveryHook(private val host: MatchHost, private val journal: JournalPort) {
    /** onStartCommand with an intent from the app (MainActivity). Part 2: recovery on activity start. */
    fun onActivityStart() = Unit

    /** onStartCommand with a null intent: the system restarted the START_STICKY service. */
    fun onSystemRestart() {
        val entries = journal.readAll()
        when {
            entries == null -> {
                host.log.e(TAG, "journal unreadable, discarded")
                journal.clear()
                host.log.i(TAG, "restarted by system, nothing to recover")
            }
            entries.isEmpty() -> host.log.i(TAG, "restarted by system, no journal, nothing to recover")
            else -> host.log.i(TAG, "restarted by system, journal of ${entries.size} entries kept for recovery")
        }
        host.stopIfIdle()
    }

    private companion object { const val TAG = "MatchService" }
}
