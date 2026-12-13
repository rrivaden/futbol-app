package futbol.phone.health

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LifecycleResumeEffect
import futbol.phone.PhoneApp

/**
 * Foreground retry (plan D6): every time the calling screen resumes, the owed Health Connect writes
 * (`pending:*`, and synced records with no `.health` file) are retried in the Health write scope.
 * Does nothing when the application is not [PhoneApp] (Robolectric screenshot tests).
 */
@Composable
fun HealthRetryEffect() {
    val app = LocalContext.current.applicationContext as? PhoneApp
    LifecycleResumeEffect(app) {
        app?.healthWriter?.retryPendingAsync()
        onPauseOrDispose { }
    }
}
