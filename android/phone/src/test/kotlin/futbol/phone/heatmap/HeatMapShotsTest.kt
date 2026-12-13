package futbol.phone.heatmap

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import futbol.core.record.MatchRecord
import futbol.phone.ui.HeatMapSection
import futbol.phone.ui.PhoneTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Roborazzi screenshots of the Heat_Map section (task 6.31): whole Match and one Period of
 * `valid-pitch-loop.json`, "No route", and an imported Match. Baselines in
 * src/test/screenshots/heatmap_*.png; `scripts/android.sh shots record` writes them.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "w411dp-h891dp-xxhdpi")
class HeatMapShotsTest {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, record: MatchRecord, option: Int = 0) {
        val cache = HeatMapCache()
        rule.setContent {
            PhoneTheme {
                Box(Modifier.width(411.dp).background(MaterialTheme.colorScheme.background).padding(16.dp)) {
                    HeatMapSection(record, cache)
                }
            }
        }
        rule.awaitHeatMap()
        if (option != 0) {
            rule.onNodeWithTag("heatOption:$option").performClick()
            val sel = HeatMapOptions.of(record).first { it.key == option }.selection
            rule.waitUntil(5_000) { cache.peek(record, sel) != null }
            rule.waitForIdle()
            rule.awaitHeatMap()
        }
        rule.waitForIdle()
        rule.onRoot().captureRoboImage("src/test/screenshots/heatmap_$name.png")
    }

    @Test fun wholeMatch() = shot("whole", fixtureRecord("valid-pitch-loop"))

    @Test fun onePeriod() = shot("period2", fixtureRecord("valid-pitch-loop"), option = 2)

    @Test fun noRoute() = shot("no_route", fixtureRecord("valid-regulation").copy(route = emptyList()))

    @Test fun imported() = shot("imported", fixtureRecord("valid-imported-fit"))
}
