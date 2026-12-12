package futbol.wear.recovery

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import futbol.core.Strings
import futbol.wear.MainActivity
import futbol.wear.R

/**
 * "Match recovered" notification of the restart path that cannot go foreground (phase 5 plan
 * §2): tapping it opens MainActivity, whose start runs the recovery with the full type set.
 */
class RecoveryNotice(private val context: Context) {
    /** True when the notification was posted; false when POST_NOTIFICATIONS is not granted. */
    fun post(): Boolean {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, Strings.text("MatchRecovered"), NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(
            context, 1,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setContentTitle(Strings.text("MatchRecovered"))
            .setSmallIcon(R.drawable.ic_stat_futbol)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, n)
        return true
    }

    companion object {
        const val CHANNEL = "recovery"
        const val NOTIFICATION_ID = 2
    }
}
