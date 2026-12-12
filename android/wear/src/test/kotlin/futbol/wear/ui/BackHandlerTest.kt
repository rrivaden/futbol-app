package futbol.wear.ui
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import futbol.core.MatchState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/** Requirement 3.6, Parity F19: back never exits during a Match; on an overlay it closes only the overlay. */
@RunWith(RobolectricTestRunner::class)
class BackHandlerTest {
    @get:Rule val rule = createAndroidComposeRule<ComponentActivity>()
    private val wear = FakeWear()
    private fun frame() = rule.frame()
    private fun back() {
        rule.runOnUiThread { rule.activity.onBackPressedDispatcher.onBackPressed() }
        frame()
    }
    private fun show() {
        rule.mainClock.autoAdvance = false
        rule.setContent { WearRoot(wear.screen.value, false, wear) }
        frame()
    }
    @Test
    fun backOnTheMatchMenuClosesOnlyTheMenu() {
        wear.intent { it.onButton() } // kickoff
        show()
        rule.press("content", 850)
        rule.onNodeWithTag("menu").assertIsDisplayed()
        back()
        rule.onNodeWithTag("menu").assertDoesNotExist()
        rule.onNodeWithTag("page:0").assertIsDisplayed()
        assertEquals(MatchState.Id.PLAYING, wear.c.getState())
        assertEquals(0, wear.finished)
        assertFalse(rule.activity.isFinishing)
    }
    @Test
    fun backOnAConfirmationInSidelineClosesOnlyTheDialog() {
        wear.intent { it.onButton() }
        wear.intent { it.onButton() } // PAUSED
        show()
        rule.press("content", 100) { bottomCenter.copy(y = bottomCenter.y - 10f) }
        rule.onNodeWithTag("confirm").assertIsDisplayed()
        back()
        rule.onNodeWithTag("confirm").assertDoesNotExist()
        assertEquals(MatchState.Id.PAUSED, wear.c.getState())
        assertEquals(0, wear.finished)
    }
    @Test
    fun backWithNoOverlayDuringAMatchDoesNothingAndOnPreMatchFinishes() {
        show()
        back()
        assertEquals(1, wear.finished)
        rule.runOnUiThread { wear.intent { it.onButton() } }
        frame()
        back()
        assertEquals(MatchState.Id.PLAYING, wear.c.getState())
        assertEquals(1, wear.finished)
        rule.onNodeWithTag("page:0").assertIsDisplayed()
    }
}
