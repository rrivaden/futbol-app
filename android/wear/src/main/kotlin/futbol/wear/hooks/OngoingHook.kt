package futbol.wear.hooks

import android.app.Notification
import android.os.SystemClock
import futbol.wear.MatchService
import futbol.wear.ongoing.ClockStatus
import futbol.wear.ongoing.OngoingMatch

/**
 * The foreground notification and its Ongoing Activity (task 5.4: [OngoingMatch], chronometer
 * status on the watch-face chip, touch intent to MainActivity). MatchService calls [notification]
 * for startForeground, [onUpdate] after each publish while foreground (the status changes only on
 * state changes and when Count down passes the Period Length) and [onForegroundStop] after the
 * notification was removed at the Match end.
 */
class OngoingHook(private val service: MatchService) {
    companion object {
        const val CHANNEL = OngoingMatch.CHANNEL
        const val NOTIFICATION_ID = OngoingMatch.NOTIFICATION_ID
    }

    private val match = OngoingMatch(service)

    private fun status(): ClockStatus =
        ClockStatus.of(service.controller, service.settings.clockDown(), SystemClock.elapsedRealtime())

    fun notification(): Notification = match.notification(status())

    /** Called after each publish while foreground. */
    fun onUpdate() {
        match.update(status())
    }

    fun onForegroundStop() = match.stop()
}
