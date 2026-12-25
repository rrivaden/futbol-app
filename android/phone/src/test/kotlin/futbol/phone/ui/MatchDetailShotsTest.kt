package futbol.phone.ui
import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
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
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
/**
 * Task 6.5: Roborazzi screenshots of the match detail (regulation fixture with a route, the same
 * record with no route samples, an imported Match) and of every Health Connect status row state.
 * The screen is tall so the whole scrolled column fits. Baselines: src/test/screenshots/detail/.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "en-rGB-w411dp-h2400dp-mdpi")
class MatchDetailShotsTest {
    @get:Rule val rule = createComposeRule()
    private val store = MatchStore(MemoryStoreIo(), TestLogger())
    private lateinit var locale: Locale
    private lateinit var zone: TimeZone
    @Before fun pin() {
        locale = Locale.getDefault(); zone = TimeZone.getDefault()
        Locale.setDefault(Locale.UK); TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
    }
    @After fun restore() { Locale.setDefault(locale); TimeZone.setDefault(zone) }
    private fun record(name: String): MatchRecord =
        (MatchRecordCodec.decode(Fixtures.matchRecord(name)) as MatchRecordCodec.Decoded.Ok).record
    private fun put(name: String): MatchRecord = record(name).also { store.put(it.id, Fixtures.matchRecord(name)) }
    private fun shot(name: String, ui: @Composable () -> Unit) {
        rule.setContent { PhoneTheme { Surface(Modifier.fillMaxSize()) { ui() } } }
        rule.waitForIdle()
        rule.onRoot().captureRoboImage("src/test/screenshots/detail/$name.png")
    }
    @Composable private fun DetailScreen(id: String) = MatchDetailScreen(store, id, onBack = {}, onRetry = {})
    @Test fun regulationWithRoute() {
        val reg = put("valid-regulation")
        assertTrue(reg.route.isNotEmpty())
        store.setHealthState(reg.id, HealthState.WRITTEN)
        shot("detail_route") { DetailScreen(reg.id) }
    }
    @Test fun noRouteSamples() {
        // No shared fixture has an empty route (checked in shared/fixtures/match-record/), so the
        // regulation record is stored again without its route samples.
        val bare = record("valid-regulation").copy(id = "5e1d0c4a-0000-4000-8000-0000000000cc", route = emptyList())
        store.put(bare.id, MatchRecordCodec.encode(bare))
        store.setHealthState(bare.id, HealthState.WRITTEN)
        shot("detail_noRoute") { DetailScreen(bare.id) }
    }
    @Test fun imported() {
        val imp = put("valid-imported-fit")
        assertTrue(imp.importRef != null)
        shot("detail_imported") { DetailScreen(imp.id) }
    }
    private fun statusRow(name: String, r: MatchRecord, s: HealthStatus) = shot("detail_status_$name") {
        Box(Modifier.fillMaxWidth().padding(16.dp)) { SourceStatusRow(r, s, onRetry = {}) }
    }
    @Test fun statusWritten() = statusRow("written", record("valid-regulation"), HealthStatus.Written)
    @Test fun statusPending() = statusRow("pending", record("valid-regulation"), HealthStatus.Pending)
    @Test fun statusPermission() = statusRow("permission", record("valid-regulation"), HealthStatus.PermissionNeeded)
    @Test fun statusImported() = statusRow("imported", record("valid-imported-fit"), HealthStatus.NotInHealthConnect)
}
