package futbol.wear.ongoing

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.wear.ongoing.OngoingActivity
import androidx.wear.ongoing.Status
import futbol.wear.MainActivity
import futbol.wear.R

/**
 * The foreground notification with its Ongoing Activity (design "Wear OS app": `OngoingActivity`
 * with a `Status` chronometer part for the Match Clock, MainActivity as the touch intent).
 * [notification] builds and applies it for startForeground; [update] changes the status only when
 * the chip would change (state change, Count down passing the Period Length); [stop] forgets it
 * after stopForeground(STOP_FOREGROUND_REMOVE) has removed the notification at the Match end.
 */
class OngoingMatch(private val context: Context) {
    companion object {
        const val CHANNEL = "match"
        const val NOTIFICATION_ID = 1
        const val TITLE = "Match"
        const val TEMPLATE = "#period# #clock#"

        /** The chronometer status: Period label text part and a timer (down) or stopwatch (up) part. */
        fun status(s: ClockStatus): Status {
            val clock: Status.Part = when {
                s.countDown && s.running -> Status.TimerPart(s.baseMs)
                s.countDown -> Status.TimerPart(s.baseMs, s.nowMs)
                s.running -> Status.StopwatchPart(s.baseMs)
                else -> Status.StopwatchPart(s.baseMs, s.nowMs)
            }
            return Status.Builder()
                .addTemplate(TEMPLATE)
                .addPart("period", Status.TextPart(s.label))
                .addPart("clock", clock)
                .build()
        }
    }

    private var activity: OngoingActivity? = null
    private var last: ClockStatus? = null

    /** Applied status, for tests. */
    internal val current: ClockStatus? get() = last

    fun notification(s: ClockStatus): Notification {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, TITLE, NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setContentTitle(TITLE)
            .setSmallIcon(R.drawable.ic_stat_futbol)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        val oa = OngoingActivity.Builder(context, NOTIFICATION_ID, builder)
            .setStaticIcon(R.drawable.ic_stat_futbol)
            .setTouchIntent(open)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setTitle(TITLE)
            .setStatus(status(s))
            .build()
        oa.apply(context)
        activity = oa
        last = s
        return builder.build()
    }

    /** Re-posts the status when it differs from the applied one; returns whether it did. */
    fun update(s: ClockStatus): Boolean {
        val oa = activity ?: return false
        if (s.sameAs(last)) return false
        try {
            oa.update(context, status(s))
        } catch (e: SecurityException) {
            return false // POST_NOTIFICATIONS revoked mid-Match: keep the last status
        }
        last = s
        return true
    }

    fun stop() {
        activity = null
        last = null
    }
}
