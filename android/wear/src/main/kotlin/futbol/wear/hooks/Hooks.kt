package futbol.wear.hooks

import android.content.Context
import futbol.core.Logger
import futbol.core.MatchController

/**
 * What a hook may use from MatchService. Hooks are the seams of phase 5 plan §1 (finding 12):
 * MatchService and MainActivity call them from task 5.1 on, and the later tasks replace only
 * the hook files they own.
 */
interface MatchHost {
    val context: Context
    val controller: MatchController
    val log: Logger
    /** Publishes a new screen state (main thread). */
    fun publish()
    /** Stops the service when no UI is visible, no Match is in progress and it is not foreground. */
    fun stopIfIdle()
    /** Marks the service as recovering (ScreenState.recovering) while a recovery step runs. */
    fun setRecovering(on: Boolean)
}
