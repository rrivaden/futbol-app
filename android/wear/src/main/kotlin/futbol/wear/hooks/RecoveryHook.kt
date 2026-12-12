package futbol.wear.hooks

import android.content.pm.ServiceInfo
import futbol.core.JournalPort
import futbol.core.MatchState
import futbol.wear.perm.Granted
import futbol.wear.perm.ServiceTypes
import futbol.wear.recovery.RecoveryCoordinator
import futbol.wear.recovery.RecoveryNotice

/** What the recovery paths need from MatchService beyond [MatchHost]. */
interface RecoveryHost : MatchHost {
    val isForeground: Boolean
    /** Foreground-service types of the current foreground state (0 when not foreground). */
    val foregroundTypes: Int
    fun granted(): Granted
    /** startForeground with [types]; throws what the platform throws. */
    fun enterForeground(types: Int)
    fun leaveForeground()
    /** Runs [block] on the main thread (lifecycle scope). */
    fun launch(block: suspend () -> Unit)
}

/**
 * Restart and recovery paths (design "Match_Journal and recovery", phase 5 plan §2).
 *
 * System restart (null intent; MatchService has logged I "restarted by system"):
 *  - no journal → I, orphan cleanup, stop; unreadable → E, discarded, stop;
 *  - a journal → startForeground with the granted types minus LOCATION (a restart is not
 *    allowed the location type in the background), then [RecoveryCoordinator.recover]. An
 *    empty type set or a throwing startForeground (ServiceStartNotAllowedException incl.
 *    ForegroundServiceStartNotAllowedException and MissingForegroundServiceTypeException,
 *    SecurityException) → W, "Match recovered" notification when POST_NOTIFICATIONS is granted,
 *    else W "recovery waits for app start"; stop, journal untouched. startForeground is tried
 *    before the replay, so a failure never leaves a recovered-and-cleared journal behind.
 *
 * Activity start (intent from MainActivity): in a Match, an existing foreground state with fewer
 * types is upgraded to the full set; in PreMatch with a journal, startForeground with the full
 * set and recover; with no journal, the orphan cleanup.
 */
class RecoveryHook(
    private val host: RecoveryHost,
    private val journal: JournalPort,
    private val coordinator: RecoveryCoordinator,
    private val notice: RecoveryNotice,
) {
    private var busy = false

    fun onActivityStart() {
        if (busy) return
        val full = ServiceTypes.forGranted(host.granted())
        if (host.controller.getState() != MatchState.Id.PRE_MATCH) {
            if (host.isForeground && full != 0 && full != host.foregroundTypes) {
                try {
                    host.enterForeground(full)
                    host.log.i(TAG, "foreground upgraded to the full type set")
                } catch (e: Exception) {
                    host.log.w(TAG, "foreground upgrade failed: ${e.javaClass.simpleName}")
                }
            }
            return
        }
        val entries = journal.readAll()
        if (entries == null) {
            host.log.e(TAG, "journal unreadable, discarded")
            journal.clear()
        }
        if (entries.isNullOrEmpty()) {
            cleanOrphans(stop = false)
            return
        }
        if (full == 0) {
            host.log.w(TAG, "recovery without foreground: no service type permitted")
        } else {
            try {
                host.enterForeground(full)
            } catch (e: Exception) {
                host.log.w(TAG, "recovery without foreground: ${e.javaClass.simpleName}")
            }
        }
        recover()
    }

    fun onSystemRestart() {
        if (busy || host.controller.getState() != MatchState.Id.PRE_MATCH) return
        val entries = journal.readAll()
        when {
            entries == null -> {
                host.log.e(TAG, "journal unreadable, discarded")
                journal.clear()
                host.log.i(TAG, "restarted by system, nothing to recover")
                cleanOrphans(stop = true)
                return
            }
            entries.isEmpty() -> {
                host.log.i(TAG, "restarted by system, no journal, nothing to recover")
                cleanOrphans(stop = true)
                return
            }
        }
        val types = ServiceTypes.forGranted(host.granted()) and ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION.inv()
        if (types == 0) {
            host.log.w(TAG, "restart: no foreground service type without location")
            notifyAndStop()
            return
        }
        try {
            host.enterForeground(types)
        } catch (e: Exception) {
            host.log.w(TAG, "restart: startForeground failed: ${e.javaClass.simpleName}")
            notifyAndStop()
            return
        }
        host.log.i(TAG, "restarted by system, recovering a journal of ${entries!!.size} entries")
        recover()
    }

    private fun recover() {
        busy = true
        host.setRecovering(true)
        host.launch {
            val out = try {
                coordinator.recover()
            } finally {
                busy = false
                host.setRecovering(false)
            }
            if (out == RecoveryCoordinator.Outcome.NOTHING || out == RecoveryCoordinator.Outcome.DISCARDED) {
                if (host.isForeground) host.leaveForeground()
                host.stopIfIdle()
            }
            host.publish()
        }
    }

    private fun notifyAndStop() {
        if (notice.post()) {
            host.log.i(TAG, "Match recovered notification posted")
        } else {
            host.log.w(TAG, "recovery waits for app start")
        }
        host.stopIfIdle()
    }

    private fun cleanOrphans(stop: Boolean) {
        busy = true
        host.launch {
            try {
                coordinator.cleanOrphans {
                    host.controller.getState() == MatchState.Id.PRE_MATCH && journal.readAll().isNullOrEmpty()
                }
            } finally {
                busy = false
            }
            host.publish()
            if (stop) host.stopIfIdle()
        }
    }

    private companion object { const val TAG = "MatchService" }
}
