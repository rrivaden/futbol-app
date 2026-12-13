package futbol.phone.heatmap

import android.app.Application
import androidx.compose.ui.test.SemanticsNodeInteractionsProvider
import androidx.compose.ui.test.junit4.ComposeContentTestRule
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import futbol.core.heat.HeatMap
import futbol.core.heat.HeatMapModel
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import futbol.phone.ui.HeatMapSection
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

internal fun fixtureRecord(name: String): MatchRecord =
    (MatchRecordCodec.decode(Fixtures.matchRecord(name)) as MatchRecordCodec.Decoded.Ok).record

/** Waits until the section shows a grid or the placeholder (the model is computed off the main thread). */
internal fun ComposeContentTestRule.awaitHeatMap() = waitUntil(5_000) {
    shown("heatMapCanvas") || shown("heatNoRoute")
}

internal fun SemanticsNodeInteractionsProvider.shown(tag: String) =
    onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()

/** Task 6.31: Heat_Map section (selector, grid or "No route", one computation per selection). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class HeatMapSectionTest {
    @get:Rule val rule = createComposeRule()

    private fun show(record: MatchRecord, cache: HeatMapCache = HeatMapCache()) {
        rule.setContent { HeatMapSection(record, cache) }
        rule.awaitHeatMap()
    }

    @Test
    fun optionsForTwoAndFourPeriods() {
        assertEquals(
            listOf(null, "1st half", "2nd half"),
            HeatMapOptions.of(fixtureRecord("valid-regulation")).map { it.label },
        )
        assertEquals(
            listOf(null, "1st half", "2nd half", "1st ET half", "2nd ET half"),
            HeatMapOptions.of(fixtureRecord("valid-knockout-et-shootout")).map { it.label },
        )
        show(fixtureRecord("valid-knockout-et-shootout"))
        rule.onNodeWithContentDescription("Whole match").assertExists()
        rule.onNodeWithContentDescription("2nd ET half").assertExists()
        (0..4).forEach { rule.onNodeWithTag("heatOption:$it").assertExists() }
    }

    @Test
    fun wholeMatchShowsGrid() {
        show(fixtureRecord("valid-pitch-loop"))
        assertTrue(rule.shown("heatMapCanvas"))
    }

    @Test
    fun selectionWithoutPointsShowsNoRoute() {
        val reg = fixtureRecord("valid-regulation")
        val p1 = reg.periods.first { it.period == 1 }
        val firstHalfOnly = reg.copy(route = reg.route.filter { it.epochMs in p1.kickoffEpochMs..p1.endEpochMs })
        assertTrue(firstHalfOnly.route.isNotEmpty())
        show(firstHalfOnly)
        assertTrue(rule.shown("heatMapCanvas"))
        rule.onNodeWithTag("heatOption:2").performClick()
        rule.waitUntil(5_000) { rule.shown("heatNoRoute") }
        assertTrue(!rule.shown("heatMapCanvas"))
    }

    @Test
    fun emptyRouteShowsNoRoute() {
        show(fixtureRecord("valid-regulation").copy(route = emptyList()))
        assertTrue(rule.shown("heatNoRoute"))
    }

    @Test
    fun modelComputedOncePerSelection() {
        val cache = HeatMapCache()
        show(fixtureRecord("valid-pitch-loop"), cache)
        assertEquals(1, cache.computed)
        rule.onNodeWithTag("heatOption:1").performClick()
        rule.waitUntil(5_000) { cache.computed == 2 }
        rule.awaitHeatMap()
        rule.onNodeWithTag("heatOption:0").performClick()
        rule.onNodeWithTag("heatOption:1").performClick()
        rule.onNodeWithTag("heatOption:0").performClick()
        rule.waitForIdle()
        rule.awaitHeatMap()
        assertEquals(2, cache.computed)
    }

    @Test
    fun importedMatchYieldsModelWithoutError() {
        val imp = fixtureRecord("valid-imported-fit")
        HeatMapOptions.of(imp).forEach { o ->
            val m = HeatMap.compute(imp, o.selection)
            assertTrue(m is HeatMapModel.Grid || m == HeatMapModel.NoRoute)
        }
        show(imp)
        assertTrue(rule.shown("heatMapCanvas") || rule.shown("heatNoRoute"))
        (1..4).forEach { rule.onNodeWithTag("heatOption:$it").assertExists() }
    }
}
