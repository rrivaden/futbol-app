package futbol.wear.ui
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.DpRect
import futbol.wear.shots.FixedTime
import futbol.wear.shots.Fixtures
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
/**
 * Requirement 7.6: the ambient screen keeps the positions of the awake Data Page 0 rows on the
 * same shape. The score row and the Match Clock (tags `score` and `clock`) of `data0_playing` and
 * its ambient screen may differ by at most 2 dp.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
abstract class AmbientLayoutTest(private val shape: String) {
    @get:Rule val rule = createComposeRule()
    private fun bounds(ambient: Boolean): Map<String, DpRect> {
        val m = Fixtures.playing()
        val state = mutableStateOf(ambient)
        rule.mainClock.autoAdvance = false
        rule.setContent {
            CompositionLocalProvider(LocalTimeSource provides FixedTime) { WearRoot(m.screen(), state.value, m) }
        }
        rule.frame()
        val awake = listOf("score", "clock").associateWith { rule.onNodeWithTag(it).getBoundsInRoot() }
        state.value = !ambient
        rule.frame()
        val other = listOf("score", "clock").associateWith { rule.onNodeWithTag(it).getBoundsInRoot() }
        return awake.mapKeys { "a:" + it.key } + other.mapKeys { "b:" + it.key }
    }
    @Test fun scoreAndClockKeepTheirPositions() {
        val b = bounds(ambient = false)
        for (tag in listOf("score", "clock")) {
            val awake = b.getValue("a:$tag")
            val amb = b.getValue("b:$tag")
            val d = maxOf(
                (awake.left - amb.left).value, (awake.top - amb.top).value,
                (awake.right - amb.right).value, (awake.bottom - amb.bottom).value,
            )
            val dMin = minOf(
                (awake.left - amb.left).value, (awake.top - amb.top).value,
                (awake.right - amb.right).value, (awake.bottom - amb.bottom).value,
            )
            assertTrue("$tag on $shape moved: awake $awake, ambient $amb", d <= 2f && dMin >= -2f)
        }
    }
}
@Config(qualifiers = "en-rUS-w227dp-h227dp-small-notlong-round-watch-xhdpi-keyshidden-nonav")
class LargeRoundAmbientLayoutTest : AmbientLayoutTest("large round")
@Config(qualifiers = "en-rUS-w192dp-h192dp-small-notlong-round-watch-xhdpi-keyshidden-nonav")
class SmallRoundAmbientLayoutTest : AmbientLayoutTest("small round")
@Config(qualifiers = "en-rUS-w192dp-h192dp-small-notlong-notround-watch-xhdpi-keyshidden-nonav")
class SquareAmbientLayoutTest : AmbientLayoutTest("square")
