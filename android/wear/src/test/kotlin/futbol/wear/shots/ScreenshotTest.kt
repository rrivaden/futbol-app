package futbol.wear.shots
import androidx.compose.foundation.background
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
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.core.GpsQuality
import futbol.core.MatchState
import futbol.core.present.MenuModel
import futbol.wear.ui.ActionBar
import futbol.wear.ui.AmbientScreen
import futbol.wear.ui.ConfirmDialog
import futbol.wear.ui.DataPageScreen
import futbol.wear.ui.MenuScreen
import futbol.wear.ui.NumberPicker
import futbol.wear.ui.OverlayView
import futbol.wear.ui.SettingsScreen
import futbol.wear.ui.SummaryScreen
import futbol.wear.ui.WearColors
import futbol.wear.ui.WearRoot
import futbol.wear.ui.WearView
import futbol.wear.ui.FutbolWearTheme
import futbol.wear.ui.HeaderTime
import futbol.wear.ui.LocalOverlay
import futbol.wear.ui.LocalTimeSource
import futbol.wear.ui.WearMatchScaffold
import futbol.wear.ui.confirmLabel
import futbol.wear.ui.frame
import futbol.wear.ui.headerTitle
import futbol.wear.ui.maxHrChoices
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
/**
 * Roborazzi screenshots of every Wear screen and overlay (task 5.7, Requirement 13.2), from the
 * presenter fixtures in [Fixtures]. Each image is taken on a round and a square watch
 * ([RoundScreenshotTest], [SquareScreenshotTest]); baselines live in src/test/screenshots/<shape>/.
 * `scripts/android.sh shots record` writes them, `scripts/android.sh shots` compares.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
abstract class ScreenshotTest(private val shape: String) {
    @get:Rule val rule = createComposeRule()
    private var content by mutableStateOf<@Composable () -> Unit>({})
    private var current by mutableStateOf("")
    private var started = false
    /** Renders [ui] on the watch background and captures it as <shape>/<name>.png. */
    private fun shot(name: String, ui: @Composable () -> Unit) {
        content = ui
        current = name
        if (!started) {
            started = true
            rule.mainClock.autoAdvance = false
            rule.setContent {
                FutbolWearTheme {
                    CompositionLocalProvider(LocalTimeSource provides FixedTime) {
                        Box(Modifier.fillMaxSize().background(WearColors.bg)) { key(current) { content() } }
                    }
                }
            }
        }
        rule.frame()
        rule.frame()
        rule.onRoot().captureRoboImage("src/test/screenshots/$shape/$name.png")
    }
    /** The production router on a fixture (page 0, no local overlay). */
    private fun state(name: String, m: ShotMatch, unsynced: Int = 0) {
        val s = m.screen(unsynced)
        shot(name) { WearRoot(s, ambient = false, actions = m) }
    }
    /**
     * The router's layout for a page other than 0 or a local overlay, as MatchUi draws it: the
     * body in [WearMatchScaffold] inside a content-sized box above the Action_Bar, the header
     * from the root box, then the overlay. [page] of [pages] drives the indicator and the title.
     */
    private fun framed(
        name: String,
        v: WearView,
        overlay: (@Composable () -> Unit)? = null,
        page: Int = 0,
        pages: Int = 1,
        body: @Composable () -> Unit,
    ) {
        shot(name) {
            Box(Modifier.fillMaxSize()) {
                Column(Modifier.fillMaxSize()) {
                    Box(Modifier.fillMaxWidth().weight(1f)) {
                        if (v.state == MatchState.Id.SAVE_MENU) body() else WearMatchScaffold(pages, page) { body() }
                    }
                    v.actionBar?.let { ActionBar(it, {}, locked = v.locked) }
                }
                if (v.state != MatchState.Id.SAVE_MENU) {
                    val (title, colour) = headerTitle(v, page)
                    HeaderTime(title, colour)
                }
                overlay?.invoke()
            }
        }
    }
    @Test fun preMatch() {
        state("preMatch_gpsNone_hrNone", Fixtures.preMatch(GpsQuality.NONE, null))
        state("preMatch_gpsWeak_unsynced3", Fixtures.preMatch(GpsQuality.WEAK, false), unsynced = 3)
        state("preMatch_gpsOk_hrOk", Fixtures.preMatch(GpsQuality.OK, true))
    }
    @Test fun dataPages() {
        val playing = Fixtures.playing()
        state("data0_playing", playing)
        framed("data1_playing", playing.view(), page = 1, pages = 2) { DataPageScreen(playing.view().dataPage!!, 1) }
        val locked = Fixtures.playing().apply { c.setLocked(true) }
        state("data0_locked", locked)
        framed("data1_locked", locked.view(), page = 1, pages = 2) { DataPageScreen(locked.view().dataPage!!, 1) }
        val noGps = Fixtures.playing(gps = GpsQuality.NONE)
        state("data0_noGps", noGps)
        framed("data1_noGps", noGps.view(), page = 1, pages = 2) { DataPageScreen(noGps.view().dataPage!!, 1) }
        state("data0_stoppage", Fixtures.stoppage())
        state("data0_countdown", Fixtures.playing(clockDown = true))
        state("data0_scoreOff", Fixtures.playing(scoreOn = false))
    }
    @Test fun sideline() = state("sideline", Fixtures.sideline().also { Fixtures.check(it, MatchState.Id.PAUSED) })
    @Test fun breaks() {
        state("break_halfTime", Fixtures.halfTime().also { Fixtures.check(it, MatchState.Id.HALFTIME) })
        state("break_fullTime", Fixtures.fullTime().also { Fixtures.check(it, MatchState.Id.FULL_TIME) })
        state("break_etHalfTime", Fixtures.etHalfTime().also { Fixtures.check(it, MatchState.Id.HALFTIME) })
    }
    @Test fun shootout() {
        state("shootout", Fixtures.shootout(decided = false).also { Fixtures.check(it, MatchState.Id.SHOOTOUT) })
        state("shootout_decided", Fixtures.shootout(decided = true))
        state("shootout_hidden", Fixtures.shootoutHidden().also { Fixtures.check(it, MatchState.Id.SHOOTOUT) })
    }
    @Test fun summaryPages() {
        for ((label, m) in listOf("stopped" to Fixtures.summaryStopped(), "shootout" to Fixtures.summaryShootout())) {
            Fixtures.check(m, MatchState.Id.SUMMARY)
            val v = m.view()
            val pages = v.summary!!.pages.size
            assertTrue("summary has pages", pages > 1)
            for (p in 0 until pages) framed("summary_${label}_$p", v, page = p, pages = pages) { SummaryScreen(v.summary!!, p) }
        }
    }
    @Test fun menus() {
        val playing = Fixtures.playing()
        val pv = playing.view()
        framed("menu_match_playing", pv, { MenuScreen(pv.matchMenu!!) {} }) { DataPageScreen(pv.dataPage!!, 0) }
        val due = Fixtures.stoppage()
        val dv = due.view()
        framed("menu_halfPrompt", dv, { MenuScreen(dv.halfPrompt!!) {} }) { DataPageScreen(dv.dataPage!!, 0) }
        framed("confirm_endHalf", dv, { ConfirmDialog(dv.endHalfConfirmText, confirmLabel(LocalOverlay.Ask.END_HALF, dv), false, {}, {}) }) { DataPageScreen(dv.dataPage!!, 0) }
        val ht = Fixtures.halfTime().view()
        framed("menu_match_halfTime", ht, { MenuScreen(ht.matchMenu!!) {} }) {}
        framed("confirm_endMatch", ht, { ConfirmDialog(MenuModel.endMatchConfirmText(), confirmLabel(LocalOverlay.Ask.END_MATCH, ht), true, {}, {}) }) {}
        val ft = Fixtures.fullTime().view()
        framed("menu_fullTime", ft, { MenuScreen(ft.fullTimeMenu!!) {} }) {}
        val so = Fixtures.shootout(decided = false).view()
        framed("menu_match_shootout", so, { MenuScreen(so.matchMenu!!) {} }) {}
        framed("confirm_endShootout", so, { ConfirmDialog(MenuModel.endShootoutConfirmText(), confirmLabel(LocalOverlay.Ask.END_SHOOTOUT, so), true, {}, {}) }) {}
        val save = Fixtures.saveMenu()
        Fixtures.check(save, MatchState.Id.SAVE_MENU)
        state("menu_save", save)
        val sv = save.view()
        framed("confirm_discard", sv, { ConfirmDialog(MenuModel.discardConfirmText(), confirmLabel(LocalOverlay.Ask.DISCARD, sv), true, {}, {}) }) { MenuScreen(sv.saveMenu!!) {} }
    }
    @Test fun settings() {
        val m = ShotMatch()
        shot("settings") { SettingsScreen(m, m.settings) {} }
        shot("settings_picker_halfLength") { NumberPicker(MenuModel.halfLengthChoices(m.settings)) {} }
        shot("settings_picker_maxHr") { NumberPicker(maxHrChoices(m.settings)) {} }
        val inMatch = Fixtures.playing()
        shot("settings_inMatch") { SettingsScreen(inMatch, inMatch.settings) {} }
    }
    @Test fun overlays() {
        val m = Fixtures.playing()
        val v = m.view()
        for ((name, e) in Fixtures.overlays) {
            framed("overlay_$name", v, { OverlayView(e) }) { DataPageScreen(v.dataPage!!, 0) }
        }
    }
    @Test fun ambient() {
        fun amb(name: String, m: ShotMatch) {
            val v = m.view()
            shot(name) { AmbientScreen(v.ambient, v.actionBar?.label) }
        }
        amb("ambient", Fixtures.ambient(scoreOn = true))
        amb("ambient_scoreOff", Fixtures.ambient(scoreOn = false))
        amb("ambient_sideline", Fixtures.sideline())
        amb("ambient_break", Fixtures.halfTime())
    }
}
/** The fixed "10:09" of every screenshot header (the system time in production). */
object FixedTime : androidx.wear.compose.material3.TimeSource {
    @Composable override fun currentTime(): String = "10:09"
}
/** Wear OS large round, 454 x 454 px. */
@Config(qualifiers = "en-rUS-w227dp-h227dp-small-notlong-round-watch-xhdpi-keyshidden-nonav")
class RoundScreenshotTest : ScreenshotTest("round")
/** Wear OS square, 384 x 384 px. */
@Config(qualifiers = "en-rUS-w192dp-h192dp-small-notlong-notround-watch-xhdpi-keyshidden-nonav")
class SquareScreenshotTest : ScreenshotTest("square")
