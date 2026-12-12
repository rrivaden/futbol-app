package futbol.wear.ui
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import futbol.core.MatchState
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/** Requirements 2.1, 3.1-3.5: state routing, Action_Bar, taps through InputPolicy, pages, ambient. */
@RunWith(RobolectricTestRunner::class)
class WearRootTest {
    @get:Rule val rule = createComposeRule()
    private val wear = FakeWear()
    private val ambient = mutableStateOf(false)
    private fun frame() = rule.frame()
    private fun show() {
        rule.mainClock.autoAdvance = false
        rule.setContent { WearRoot(wear.screen.value, ambient.value, wear) }
        frame()
    }
    private fun tapAt(fx: Float, fy: Float) = rule.press("content", 100) { Offset(width * fx, height * fy) }
    @Test
    fun routesEveryStateFromPreMatchToTheSaveMenu() {
        show()
        rule.onNodeWithTag("screen:PRE_MATCH").assertIsDisplayed()
        rule.onNodeWithTag("actionBar").assertIsDisplayed()
        rule.runOnUiThread { wear.intent { it.onButton() } }
        frame()
        rule.onNodeWithTag("page:0").assertIsDisplayed()
        rule.onNodeWithTag("actionBar").performClick() // Sideline
        frame()
        assertEquals(MatchState.Id.PAUSED, wear.c.getState())
        rule.onNodeWithTag("screen:PAUSED").assertIsDisplayed()
        tapAt(0.75f, 0.25f) // top-right quadrant: Stop
        assertEquals(MatchState.Id.SUMMARY, wear.c.getState())
        rule.onNodeWithTag("summary:0").assertIsDisplayed()
        rule.onNodeWithTag("actionBar").performClick() // Options
        frame()
        assertEquals(MatchState.Id.SAVE_MENU, wear.c.getState())
        rule.onNodeWithTag("menu:SAVE").assertIsDisplayed()
        rule.onNodeWithTag("actionBar").assertDoesNotExist()
    }
    @Test
    fun goalTapOnTheLeftHalfScoresHomeAndFlashes() {
        rule.runOnUiThread { wear.intent { it.onButton() } }
        show()
        tapAt(0.25f, 0.5f)
        assertEquals(1, wear.c.homeScore())
        assertEquals(0, wear.c.awayScore())
        rule.onNodeWithTag("overlay").assertIsDisplayed()
        rule.frame(2_000)
        rule.onNodeWithTag("overlay").assertDoesNotExist()
    }
    @Test
    fun verticalDragShowsTheSecondDataPage() {
        rule.runOnUiThread { wear.intent { it.onButton() } }
        show()
        rule.drag("content", -60f, 300)
        rule.onNodeWithTag("page:1").assertIsDisplayed()
        assertEquals(0, wear.c.homeScore())
    }
    @Test
    fun ambientShowsTheAmbientScreen() {
        rule.runOnUiThread { wear.intent { it.onButton() } }
        show()
        ambient.value = true
        frame()
        rule.onNodeWithTag("content").assertDoesNotExist()
    }
}
