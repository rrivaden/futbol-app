package futbol.phone.live

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.core.MatchState
import futbol.core.live.LiveStatus
import futbol.core.live.LiveView
import futbol.phone.ui.PhoneTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Task 6.30: Roborazzi shots of the live view; statuses built by hand from [LiveStatus]. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "w411dp-h891dp-xxhdpi")
class LiveShotsTest {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, s: LiveStatus?, sinceMs: Long = 0) {
        rule.setContent {
            PhoneTheme {
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                    LiveContent(LiveView.present(s, sinceMs), onBack = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("src/test/screenshots/live_$name.png")
    }

    @Test fun playing() = shot("playing", liveStatus(3, MatchState.Id.PLAYING, clockMs = 2_820_000).copy(home = 2, away = 1))

    @Test fun sideline() = shot("sideline", liveStatus(4, MatchState.Id.PLAYING, clockMs = 1_200_000, onPitch = false))

    @Test fun breakTime() = shot("break", liveStatus(5, MatchState.Id.HALFTIME, clockMs = 2_700_000).copy(clockRunning = false))

    @Test fun notConnected() = shot("not_connected", null)
}
