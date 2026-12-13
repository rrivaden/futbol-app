package futbol.wear.ui
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.Density
import futbol.core.MatchState
import futbol.wear.shots.FixedTime
import futbol.wear.shots.Fixtures
import futbol.wear.shots.ShotMatch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
/**
 * The fit test of watch-ui-redesign "Testing (Wear OS)": every fit-set screen in its production
 * frame, at font scale 1.0 and the largest assumed step (1.24), on three shapes. Each FitFirst
 * reports its choice through [LocalFitReport]: no screen may fall through to an over-tall last
 * variant (-1), and on large round at 1.0 every screen shows its designed variant A.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
abstract class FitTest(private val shape: String, private val large: Boolean) {
    @get:Rule val rule = createComposeRule()
    private var content by mutableStateOf<@Composable () -> Unit>({})
    private var current by mutableStateOf("")
    private var started = false
    private val reports = LinkedHashMap<String, Pair<Int, List<Int>>>()
    private fun compose(name: String, scale: Float, ui: @Composable () -> Unit) {
        reports.clear()
        content = ui
        current = "$name@$scale"
        if (!started) {
            started = true
            rule.mainClock.autoAdvance = false
            rule.setContent {
                val d = LocalDensity.current
                CompositionLocalProvider(
                    LocalDensity provides Density(d.density, currentScale),
                    LocalTimeSource provides FixedTime,
                    LocalFitReport provides { tag, chosen, heights -> reports[tag] = chosen to heights },
                ) { key(current) { content() } }
            }
        }
        currentScale = scale
        rule.frame()
        rule.frame()
    }
    private var currentScale by mutableStateOf(1f)
    private fun state(m: ShotMatch): @Composable () -> Unit {
        val s = m.screen()
        return { WearRoot(s, ambient = false, actions = m) }
    }
    /** Data Page 1 in the MatchUi frame (WearRoot shows page 0 only without a drag). */
    private fun page1(m: ShotMatch): @Composable () -> Unit {
        val v = m.view()
        return {
            FutbolWearTheme {
                Column(Modifier.fillMaxSize()) {
                    Box(Modifier.fillMaxWidth().weight(1f)) { WearMatchScaffold(2, 1) { DataPageScreen(v.dataPage!!, 1) } }
                    v.actionBar?.let { ActionBar(it, {}) }
                }
            }
        }
    }
    private fun fitSet(): List<Pair<String, @Composable () -> Unit>> = listOf(
        "data0_playing" to state(Fixtures.playing()),
        "data0_stoppage" to state(Fixtures.stoppage()),
        "data1_playing" to page1(Fixtures.playing()),
        "sideline" to state(Fixtures.sideline().also { Fixtures.check(it, MatchState.Id.PAUSED) }),
        "break_halfTime" to state(Fixtures.halfTime()),
        "break_fullTime" to state(Fixtures.fullTime()),
        "shootout" to state(Fixtures.shootout(decided = false)),
        "summary_0" to state(Fixtures.summaryStopped()),
    )
    @Test fun everyScreenFits() {
        for (scale in listOf(1f, 1.24f)) {
            for ((name, ui) in fitSet()) {
                compose(name, scale, ui)
                assert(reports.isNotEmpty()) { "$name: no FitFirst report" }
                for ((tag, r) in reports) {
                    val (chosen, heights) = r
                    val where = "$name/$tag on $shape at font scale $scale, variant heights $heights px"
                    assertNotEquals("no variant fits: $where", -1, chosen)
                    if (large && scale == 1f) assertEquals("variant A expected: $where", 0, chosen)
                }
            }
        }
    }
}
@Config(qualifiers = "en-rUS-w227dp-h227dp-small-notlong-round-watch-xhdpi-keyshidden-nonav")
class LargeRoundFitTest : FitTest("large round", large = true)
@Config(qualifiers = "en-rUS-w192dp-h192dp-small-notlong-round-watch-xhdpi-keyshidden-nonav")
class SmallRoundFitTest : FitTest("small round", large = false)
@Config(qualifiers = "en-rUS-w192dp-h192dp-small-notlong-notround-watch-xhdpi-keyshidden-nonav")
class SquareFitTest : FitTest("square", large = false)
