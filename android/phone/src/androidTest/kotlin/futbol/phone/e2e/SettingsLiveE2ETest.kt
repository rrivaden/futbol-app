package futbol.phone.e2e
import android.os.SystemClock
import android.util.Log
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.SettingsModel
import futbol.core.present.MenuModel
import futbol.phone.MainActivity
import futbol.phone.settings.SettingsWiring
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
/**
 * Phone steps of the decision 3 C end to end on the paired emulators (task 6.34; host:
 * `scripts/lib/android-d3c.sh`, selection `d3c`). The real app (MainActivity, AppNav, the real
 * `SettingsSync` and `LiveClient` over the Data Layer) driven through its Compose UI. Skipped
 * unless the host passes `-e futbolD3c 1`, so the connected run of selection `phone` skips them.
 *
 * - [editHalfLength]: Settings > Half Length > a value different from the shown Half Length and
 *   ET Length (40, else 35, 30, 25); the push is pending with that value. Logs the values shown
 *   before the edit (`orig_half`, `orig_et`), the new value and the push `seq`.
 * - [reportShown] (`-e futbolHalf N -e futbolSeq S`): within 90 s the watch's report covers `seq`
 *   with Half Length N, nothing is pending, and the Settings row shows N.
 * - [restore] (`-e futbolHalf N -e futbolEt M`): pushes the values found by the first
 *   [editHalfLength] back (no UI); the watch applies them when next opened.
 * - [liveView]: Live screen: the first status within 12 s of the screen showing, then the goal the
 *   watch scores (score "1 - 0"); 22 s later Back closes the screen. Logs the epochs for the host.
 * Result lines: `E2E RESULT d3c.<key>=<value>`.
 */
@RunWith(AndroidJUnit4::class)
class SettingsLiveE2ETest {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()
    private val args = InstrumentationRegistry.getArguments()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val sync get() = SettingsWiring.sync(context)
    @Before fun hostOnly() { assumeTrue("host-driven only (-e futbolD3c 1)", args.getString("futbolD3c") == "1") }
    private fun openSettings() {
        rule.onNodeWithText("Settings").performClick()
        rule.waitUntil(10_000) { exists(TAG_HALF) }
    }
    private fun exists(tag: String) = rule.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty()
    @OptIn(ExperimentalTestApi::class)
    @Test fun editHalfLength() {
        openSettings()
        // Let the screen's first refresh read the watch's report item (it runs every 5 s).
        SystemClock.sleep(6_000)
        val shown = sync.state().values
        val half = shown[SettingsModel.KEY_HALF_LEN] as Int
        val et = shown[SettingsModel.KEY_ET_LEN] as Int
        val v = listOf(40, 35, 30, 25).first { it != half && it != et }
        val label = MenuModel.minLabel(v)
        rule.onNodeWithTag(TAG_HALF).performClick()
        rule.onNode(hasScrollToIndexAction()).performScrollToNode(hasText(label))
        rule.onNode(hasText(label) and hasClickAction() and !hasTestTag(TAG_HALF)).performClick()
        rule.waitForIdle()
        val p = sync.state().pending
        assertTrue("no pending push after the edit", p != null)
        assertEquals("pushed Half Length", v, p!!.values[SettingsModel.KEY_HALF_LEN])
        rule.onNodeWithTag(TAG_HALF).assertTextContains(label)
        result("orig_half", half); result("orig_et", et)
        result("half", v); result("seq", p.seq)
    }
    @Test fun reportShown() {
        val v = args.getString("futbolHalf")!!.toInt()
        val seq = args.getString("futbolSeq")!!.toLong()
        openSettings()
        val t0 = SystemClock.elapsedRealtime()
        val ok = runCatching {
            rule.waitUntil(90_000) {
                val s = sync.state()
                val r = s.report
                r != null && r.appliedSeq >= seq && r.values[SettingsModel.KEY_HALF_LEN] == v && s.pending == null
            }
        }.isSuccess
        val s = sync.state()
        result("report_seq", s.report?.appliedSeq ?: "none")
        result("report_half", s.report?.values?.get(SettingsModel.KEY_HALF_LEN) ?: "none")
        result("pending", s.pending?.seq ?: "none")
        assertTrue("report with appliedSeq >= $seq and Half Length $v not shown within 90 s", ok)
        result("report_ms", SystemClock.elapsedRealtime() - t0)
        rule.waitForIdle()
        rule.onNodeWithTag(TAG_HALF).assertTextContains(MenuModel.minLabel(v))
    }
    @Test fun restore() {
        val half = args.getString("futbolHalf")!!.toInt()
        val et = args.getString("futbolEt")!!.toInt()
        assertTrue("Half Length $half refused", sync.edit(SettingsModel.KEY_HALF_LEN, half))
        assertTrue("ET Length $et refused", sync.edit(SettingsModel.KEY_ET_LEN, et))
        result("seq", sync.state().pending!!.seq)
    }
    @Test fun liveView() {
        rule.onNodeWithText("Live").performClick()
        rule.waitUntil(10_000) { exists("clock") }
        val t0 = SystemClock.elapsedRealtime()
        val connected = runCatching { rule.waitUntil(15_000) { !exists("notConnected") } }.isSuccess
        val first = SystemClock.elapsedRealtime() - t0
        result("first_status_ms", if (connected) first else "none")
        assertTrue("no status within 15 s of the Live screen", connected)
        assertTrue("first status after $first ms (more than 12 s)", first <= 12_000)
        val goal = runCatching {
            rule.waitUntil(120_000) { rule.onAllNodes(hasTestTag("score") and hasText("1 - 0")).fetchSemanticsNodes().isNotEmpty() }
        }.isSuccess
        result("goal_shown_epoch", if (goal) System.currentTimeMillis() else "none")
        assertTrue("goal (1 - 0) not shown within 120 s", goal)
        // Hold the screen past two 10 s lease renewals, so the watch's cadence statuses are seen.
        SystemClock.sleep(22_000)
        Espresso.pressBack()
        rule.waitUntil(10_000) { !exists("clock") }
        result("close_epoch", System.currentTimeMillis())
        // Give the close message time to leave before the instrumentation ends the process.
        SystemClock.sleep(3_000)
    }
    private fun result(key: String, value: Any) { Log.i(TAG, "E2E RESULT d3c.$key=$value") }
    private companion object {
        const val TAG = "FutbolE2e"
        const val TAG_HALF = "row:" + SettingsModel.KEY_HALF_LEN
    }
}
