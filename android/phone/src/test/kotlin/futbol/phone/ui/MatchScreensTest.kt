package futbol.phone.ui

import android.app.Application
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.core.record.RoutePoint
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Task 6.4: match list (order, delete with confirm) and detail (route, health states, Retry). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class MatchScreensTest {
    @get:Rule val rule = createComposeRule()

    private val store = MatchStore(MemoryStoreIo(), TestLogger())

    private fun put(name: String): MatchRecord {
        val bytes = Fixtures.matchRecord(name)
        val r = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record
        store.put(r.id, bytes)
        return r
    }

    private fun list() = rule.setContent {
        MatchListScreen(store, onOpen = {}, onSettings = {}, onLive = {}, onPrivacy = {})
    }

    @Test
    fun listNewestFirstWithScoreAndChip() {
        val reg = put("valid-regulation")
        val ko = put("valid-knockout-et-shootout")
        val imp = put("valid-imported-fit")
        store.setHealthState(reg.id, HealthState.WRITTEN)
        list()
        val ids = listOf(reg, ko, imp).sortedByDescending { it.startEpochMs }.map { it.id }
        val shown = rule.onAllNodesWithTag("healthChip").fetchSemanticsNodes().size
        // The imported Match has the Garmin marker and no Health Connect chip.
        assertEquals(2, shown)
        // One line per row: score line and Playing Time (Requirement 10.1); imported Matches too.
        rule.onNodeWithText("2-1 \u00b7 Play 83:00").assertExists()
        rule.onNodeWithText("2-2 (4-3 pen) \u00b7 Play 120:00").assertExists()
        rule.onNodeWithText("1-1 (5-4 pen) \u00b7 Play 123:00").assertExists()
        rule.onNodeWithText("In Health Connect").assertExists()
        rule.onNodeWithText("Imported from Garmin").assertExists()
        assertEquals(0, rule.onAllNodesWithText("Not in Health Connect").fetchSemanticsNodes().size)
        val tops = ids.map { rule.onNodeWithTag("match:$it").fetchSemanticsNode().boundsInRoot.top }
        assertEquals(tops.sorted(), tops)
    }

    @Test
    fun rowTextHasScoreLineAndPlayingTime() {
        fun rec(name: String) = (MatchRecordCodec.decode(Fixtures.matchRecord(name)) as MatchRecordCodec.Decoded.Ok).record
        val reg = rec("valid-regulation")
        assertEquals("Play 83:00", playText(reg))
        assertEquals("2-1 \u00b7 Play 83:00", rowText(reg))
        val ko = rec("valid-knockout-et-shootout")
        assertEquals("2-2 (4-3 pen) \u00b7 Play 120:00", rowText(ko))
        // Score off with a Shootout, and score off without one.
        val pens = ko.copy(score = null, settings = ko.settings.copy(scoreOn = false))
        assertEquals("Pens 4-3 \u00b7 Play 120:00", rowText(pens))
        val off = rec("valid-score-off")
        assertNull(off.score)
        assertEquals("Full time \u00b7 Play 42:00", rowText(off))
        assertEquals("1-1 (5-4 pen) \u00b7 Play 123:00", rowText(rec("valid-imported-fit")))
        // The text is the Summary's Play value: totals.playingMs in Format.mmss.
        assertEquals("Play 00:00", playText(reg.copy(totals = reg.totals.copy(playingMs = 0))))
        assertEquals("Play 56:12", playText(reg.copy(totals = reg.totals.copy(playingMs = 3_372_999))))
    }

    @Test
    fun scoreOffRowShowsFullTimeAndPlayingTime() {
        put("valid-score-off")
        list()
        rule.onNodeWithText("Full time \u00b7 Play 42:00").assertExists()
    }

    @Test
    fun deleteAsksThenRemoves() {
        val reg = put("valid-regulation")
        list()
        rule.onNodeWithTag("delete:${reg.id}").performClick()
        rule.onNodeWithText("Delete this match?").assertIsDisplayed()
        assertTrue(store.has(reg.id))
        rule.onNodeWithTag("confirmDelete").performClick()
        rule.waitForIdle()
        assertFalse(store.has(reg.id))
        rule.onNodeWithText("No matches yet").assertIsDisplayed()
    }

    private fun detail(id: String, retried: MutableList<String> = ArrayList()) = rule.setContent {
        MatchDetailScreen(store, id, onBack = {}, onRetry = { retried += it })
    }

    @Test
    fun detailWithRouteAndWritten() {
        val reg = put("valid-regulation")
        store.setHealthState(reg.id, HealthState.WRITTEN)
        detail(reg.id)
        rule.onNodeWithTag("routeCanvas").assertExists()
        rule.onNodeWithTag("routeScale").assertExists()
        rule.onNodeWithText("1st half", substring = true).assertExists()
        rule.onNodeWithTag("healthStatus").assertExists()
        rule.onNodeWithText("In Health Connect").assertExists()
        assertEquals(0, rule.onAllNodesWithText("Retry").fetchSemanticsNodes().size)
    }

    @Test
    fun detailWithoutRouteShowsPlaceholder() {
        val reg = put("valid-regulation")
        val bare = reg.copy(id = "5e1d0c4a-0000-4000-8000-0000000000cc", route = emptyList())
        store.put(bare.id, MatchRecordCodec.encode(bare))
        detail(bare.id)
        rule.onNodeWithTag("noRoute").assertExists()
        rule.onNodeWithText("No route").assertExists()
    }

    @Test
    fun pendingShowsRetryAndCallsWriter() {
        val reg = put("valid-regulation")
        store.setHealthState(reg.id, HealthState.PENDING_ERROR + ":IOException")
        val retried = ArrayList<String>()
        detail(reg.id, retried)
        rule.onNodeWithText("Not yet in Health Connect").assertExists()
        rule.onNodeWithText("Retry").performClick()
        assertEquals(listOf(reg.id), retried)
    }

    @Test
    fun permissionNeededShowsRequestButton() {
        val reg = put("valid-regulation")
        store.setHealthState(reg.id, HealthState.PENDING_PERMISSION)
        detail(reg.id)
        rule.onNodeWithText("Health access needed").assertExists()
        rule.onNodeWithText("Allow access").assertExists()
    }

    @Test
    fun importShowsOnlyGarminMarkerWithoutRetry() {
        val imp = put("valid-imported-fit")
        detail(imp.id)
        rule.onNodeWithText("Imported from Garmin").assertExists()
        assertEquals(0, rule.onAllNodesWithText("Not in Health Connect").fetchSemanticsNodes().size)
        assertEquals(0, rule.onAllNodesWithTag("healthStatus").fetchSemanticsNodes().size)
        assertEquals(0, rule.onAllNodesWithText("Retry").fetchSemanticsNodes().size)
    }

    @Test
    fun statusMapping() {
        val reg = (MatchRecordCodec.decode(Fixtures.matchRecord("valid-regulation")) as MatchRecordCodec.Decoded.Ok).record
        assertEquals(HealthStatus.Pending, HealthStatus.of(reg, null))
        assertEquals(HealthStatus.Pending, HealthStatus.of(reg, HealthState.PENDING_UNAVAILABLE))
        assertEquals(HealthStatus.Written, HealthStatus.of(reg, HealthState.WRITTEN))
        assertEquals(HealthStatus.PermissionNeeded, HealthStatus.of(reg, HealthState.PENDING_PERMISSION))
        assertEquals(HealthStatus.NotInHealthConnect, HealthStatus.of(reg.copy(app = MatchRecord.APP_GARMIN), null))
    }

    @Test
    fun projectionIsNorthUpAndFits() {
        val route = listOf(RoutePoint(0, 40.0, -3.0, 5.0), RoutePoint(1, 40.001, -3.0, 5.0), RoutePoint(2, 40.001, -2.999, 5.0))
        val p = RouteProjection.project(route, 300f, 200f, 10f)!!
        assertTrue(p.points[1].second < p.points[0].second) // north is up
        assertTrue(p.points[2].first > p.points[1].first) // east is right
        p.points.forEach { (x, y) -> assertTrue(x in 9.9f..290.1f && y in 9.9f..190.1f) }
        assertNull(RouteProjection.project(emptyList(), 300f, 200f, 10f))
        assertEquals(50.0, RouteProjection.niceLength(73.0), 0.0)
        assertEquals("1 km", RouteProjection.lengthText(1000.0))
    }
}
