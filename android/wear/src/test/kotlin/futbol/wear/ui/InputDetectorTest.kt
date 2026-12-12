package futbol.wear.ui
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import futbol.core.InputPolicy
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/** Requirement 3.1-3.3 (design "Input on Wear OS"): the custom tap / 0.8 s hold / page-drag detector. */
@RunWith(RobolectricTestRunner::class)
class InputDetectorTest {
    @get:Rule val rule = createComposeRule()
    private var taps = 0
    private var holds = 0
    private val pages = mutableListOf<Int>()
    @Before
    fun setUp() {
        rule.mainClock.autoAdvance = false
        rule.setContent {
            Box(
                Modifier.size(200.dp).testTag("area").matchInput(
                    onTap = { _, _ -> taps++ },
                    onHold = { holds++ },
                    onPage = { pages += it },
                ),
            )
        }
        rule.mainClock.advanceTimeByFrame()
    }
    private fun press(ms: Long) = rule.press("area", ms)
    @Test
    fun verticalDragOf60dpIn300msChangesThePageWithNoHoldOrTap() {
        rule.drag("area", -60f, 300)
        rule.mainClock.advanceTimeBy(1_000)
        assertEquals(listOf(InputPolicy.SWIPE_UP), pages)
        assertEquals(0, holds)
        assertEquals(0, taps)
    }
    @Test
    fun pressOf850msCallsOnHoldOnce() {
        press(850)
        rule.mainClock.advanceTimeBy(1_000)
        assertEquals(1, holds)
        assertEquals(0, taps)
        assertEquals(emptyList<Int>(), pages)
    }
    @Test
    fun pressOf100msCallsOnTapOnce() {
        press(100)
        rule.mainClock.advanceTimeBy(1_000)
        assertEquals(1, taps)
        assertEquals(0, holds)
    }
}
