package futbol.phone.fit

import android.app.Application
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.phone.TestLogger
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import futbol.phone.ui.MatchDetailScreen
import futbol.phone.ui.MatchListScreen
import futbol.phone.ui.PhoneTheme
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Task 6.32: screenshots of a Match imported from a FIT file by [FitImporter] (list with the
 * "Imported from Garmin" marker and the "Import FIT file" button; detail). Baselines:
 * src/test/screenshots/import/import_*.png.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "en-rGB-w411dp-h2400dp-mdpi")
class ImportedShotsTest {
    @get:Rule val rule = createComposeRule()
    private val store = MatchStore(MemoryStoreIo(), TestLogger())
    private lateinit var locale: Locale
    private lateinit var zone: TimeZone
    @Before fun pin() {
        locale = Locale.getDefault(); zone = TimeZone.getDefault()
        Locale.setDefault(Locale.UK); TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
    }
    @After fun restore() { Locale.setDefault(locale); TimeZone.setDefault(zone) }

    private fun imported(): String = runBlocking {
        val r = FitImporter(store, TestLogger(), io = Dispatchers.Unconfined, main = Dispatchers.Unconfined)
            .import(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation())))
        (r as ImportResult.Imported).id
    }

    private fun shot(name: String, ui: @Composable () -> Unit) {
        rule.setContent { PhoneTheme { Surface(Modifier.fillMaxSize()) { ui() } } }
        rule.waitForIdle()
        rule.onRoot().captureRoboImage("src/test/screenshots/import/$name.png")
    }

    @Test fun importedInList() {
        imported()
        shot("import_list") { MatchListScreen(store, onOpen = {}, onSettings = {}, onLive = {}, onPrivacy = {}) }
        rule.onNodeWithTag("importFit").assertExists()
        rule.onNodeWithText("Imported from Garmin").assertExists()
    }

    @Test fun importedDetail() {
        val id = imported()
        shot("import_detail") { MatchDetailScreen(store, id, onBack = {}) }
        rule.onNodeWithText("Imported from Garmin").assertExists()
    }
}
