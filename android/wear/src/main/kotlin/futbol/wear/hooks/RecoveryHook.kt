package futbol.wear.hooks

/**
 * Restart and recovery paths (task 5.9 replaces this stub: FileJournal, RecoveryCoordinator,
 * reduced-type startForeground, "Match recovered" notification, orphan cleanup).
 * Task 5.1: no journal survives the process, so there is never anything to recover.
 */
class RecoveryHook(private val host: MatchHost) {
    /** onStartCommand with an intent from the app (MainActivity). */
    fun onActivityStart() = Unit

    /** onStartCommand with a null intent: the system restarted the START_STICKY service. */
    fun onSystemRestart() {
        host.log.i("MatchService", "restarted by system, nothing to recover")
        host.stopIfIdle()
    }
}
