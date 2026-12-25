package futbol.phone.ui
import android.app.Application
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import java.util.Locale
import java.util.TimeZone
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
/**
 * Task 6.5: Roborazzi screenshots of the match list (empty; several Matches with every chip state
 * and an imported one) and of the privacy screen. Baselines: src/test/screenshots/list/.
 * `scripts/android.sh shots record` writes them, `scripts/android.sh shots` compares.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "en-rGB-w411dp-h891dp-xxhdpi")
class MatchListShotsTest {
    @get:Rule val rule = createComposeRule()
    private val store = MatchStore(MemoryStoreIo(), TestLogger())
    private lateinit var locale: Locale
    private lateinit var zone: TimeZone
    @Before fun pin() {
        locale = Locale.getDefault(); zone = TimeZone.getDefault()
        Locale.setDefault(Locale.UK); TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
    }
    @After fun restore() { Locale.setDefault(locale); TimeZone.setDefault(zone) }
    private fun put(name: String): MatchRecord {
        val bytes = Fixtures.matchRecord(name)
        val r = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record
        store.put(r.id, bytes)
        return r
    }
    private fun shot(name: String, ui: @Composable () -> Unit) {
        rule.setContent { PhoneTheme { Surface(Modifier.fillMaxSize()) { ui() } } }
        rule.waitForIdle()
        rule.onRoot().captureRoboImage("src/test/screenshots/list/$name.png")
    }
    @Composable private fun ListScreen() = MatchListScreen(store, onOpen = {}, onSettings = {}, onLive = {}, onPrivacy = {})
    @Test fun empty() = shot("list_empty") { ListScreen() }
    @Test fun severalMatches() {
        val reg = put("valid-regulation")
        val ko = put("valid-knockout-et-shootout")
        val lost = put("valid-lost")
        put("valid-imported-fit")
        store.setHealthState(reg.id, HealthState.WRITTEN)
        store.setHealthState(ko.id, HealthState.PENDING_ERROR + ":IOException")
        store.setHealthState(lost.id, HealthState.PENDING_PERMISSION)
        assertEquals(4, store.listIds().size)
        shot("list_several") { ListScreen() }
    }
    @Test fun privacy() = shot("list_privacy") { PrivacyScreen(onBack = {}) }
}
