package futbol.wear.phased

import android.os.Build
import android.view.KeyEvent
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.test.ext.junit.runners.AndroidJUnit4
import futbol.core.Format
import futbol.core.GpsQuality
import futbol.core.MatchState
import futbol.core.Strings
import futbol.wear.Emu
import futbol.wear.StartBlock
import futbol.wear.StartGate
import futbol.wear.demo.DemoMode
import futbol.wear.health.HealthServicesGateway
import futbol.wear.health.Tracked
import futbol.wear.perm.Granted
import futbol.wear.perm.Permissions
import futbol.wear.perm.READ_HEART_RATE
import futbol.wear.ui.WearView
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** PreMatch Start pressed with STEM_1; the gate toast [textId] must appear and the Match must not start. */
private fun pressStartExpectToast(rule: androidx.compose.ui.test.junit4.ComposeTestRule, textId: String, phase: String) {
    DemoMode.requested = false
    val scenario = Emu.launch()
    val bound = Emu.bind()
    val s = bound.service
    try {
        rule.waitUntil(10_000) { rule.onAllNodesWithTag("screen:PRE_MATCH").fetchSemanticsNodes().isNotEmpty() }
        Emu.inst.sendKeyDownUpSync(KeyEvent.KEYCODE_STEM_1)
        val text = Strings.text(textId)
        rule.waitUntil(10_000) { rule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }
        Emu.result("$phase.toast", text)
        assertEquals(MatchState.Id.PRE_MATCH, Emu.state(s))
        assertFalse("foreground without a Match", Emu.onMain { s.isForeground })
    } finally {
        bound.unbind()
        scenario.close()
    }
}

/** Host step: `am force-stop`, then `pm revoke` of every runtime permission before this run. */
@RunWith(AndroidJUnit4::class)
class GatePermissionsAssertTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test fun allRevokedGivesPermissionsToast() {
        val g = Granted.of(Emu.ctx)
        val held = Permissions.gatePermissions(Build.VERSION.SDK_INT).filter { g.has(it) }
        assertTrue("host did not revoke: $held", held.isEmpty())
        assertEquals(StartBlock.PERMISSIONS, runBlocking { StartGate.forContext(Emu.ctx).check() })
        pressStartExpectToast(rule, "PermissionsNeeded", "gate-permissions")
    }
}

/**
 * Host step: `am force-stop`, revoke only the heart-rate permission, grant the rest. The Match
 * starts; HR shows "--" while distance and calories show values within 30 s.
 */
@RunWith(AndroidJUnit4::class)
class HrDeniedAssertTest {
    @Test fun heartRateDashesOthersPresent() {
        val g = Granted.of(Emu.ctx)
        assertFalse("host did not revoke $READ_HEART_RATE", g.heartRate)
        assertTrue("host did not grant activity recognition", g.activityRecognition)
        DemoMode.requested = false
        val scenario = Emu.launch()
        val bound = Emu.bind()
        val s = bound.service
        try {
            Emu.startThroughGate(s)
            val ok = Emu.waitFor(30_000) {
                val m = s.controller.snapshot()
                m.distanceM != null && m.calories != null && m.gps != GpsQuality.NONE
            }
            val m = Emu.onMain { s.controller.snapshot() }
            assertTrue("distance, calories and a fix not within 30 s: $m", ok)
            assertNull("HR value without the HR permission", m.hr)
            val p = Emu.onMain { (s.state.value?.view as? WearView)?.dataPage } ?: error("no data page")
            assertEquals(Format.NO_VALUE, p.primary.hrText)
            Emu.result("hr-denied.hr", p.primary.hrText)
            Emu.result("hr-denied.distance", "value")
            Emu.result("hr-denied.calories", "value")
        } finally {
            runCatching { Emu.endAndDiscard(s) }
            bound.unbind()
            scenario.close()
        }
    }
}

/**
 * Host step: a helper app started its own exercise (only when `OTHER_WORKOUT_APK` is given;
 * otherwise the host skips this phase with a note). Assumes the other exercise is active.
 */
@RunWith(AndroidJUnit4::class)
class OtherWorkoutAssertTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test fun otherExerciseGivesAnotherWorkoutToast() {
        Emu.grantAll()
        val tracked = runBlocking { HealthServicesGateway.of(Emu.ctx).trackedStatus() }
        assumeTrue("no other app's exercise is active ($tracked): skipped", tracked == Tracked.OTHER_APP)
        assertEquals(StartBlock.OTHER_WORKOUT, runBlocking { StartGate.forContext(Emu.ctx).check() })
        pressStartExpectToast(rule, "AnotherWorkout", "other-workout")
    }
}
