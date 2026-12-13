package futbol.phone.settings

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.core.settings.SettingsPushCodec
import futbol.core.settings.SettingsReport
import futbol.phone.TestLogger
import futbol.phone.store.MemoryStoreIo
import futbol.phone.ui.PhoneTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Task 6.30: Roborazzi shots of the settings screen. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "w411dp-h891dp-xxhdpi")
class SettingsShotsTest {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, state: SettingsSync.State) {
        rule.setContent {
            PhoneTheme {
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                    SettingsContent(state, onEdit = { _, _ -> }, onBack = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("src/test/screenshots/settings_$name.png")
    }

    @Test
    fun withReport() {
        val data = FakeSettingsData()
        data.item = SettingsPushCodec.encodeReport(
            SettingsReport(3, linkedMapOf("halfLen" to 40, "numPeriods" to 2, "etLen" to 10, "knockout" to true,
                "clockDown" to false, "position" to 3, "scoreOn" to true, "maxHr" to 190)),
        )
        shot("report", SettingsSync(MemoryStoreIo(), data, FakeTime(), TestLogger()).refresh())
    }

    @Test
    fun notConnected() {
        val data = FakeSettingsData().apply { reachable = false }
        shot("not_connected", SettingsSync(MemoryStoreIo(), data, FakeTime(), TestLogger()).refresh())
    }
}
