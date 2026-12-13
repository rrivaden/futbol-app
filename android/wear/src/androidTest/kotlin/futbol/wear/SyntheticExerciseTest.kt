package futbol.wear

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import futbol.core.Format
import futbol.core.GpsQuality
import futbol.core.MatchState
import futbol.wear.demo.DemoMode
import futbol.wear.ui.WearView
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Real Match with Health Services synthetic data (task 5.12, spike S4 method: the Wear OS 4+
 * emulator feeds synthetic data to an exercise by default; the legacy broadcast changed
 * nothing). Kickoff goes through the platform Start gate and MatchService with MainActivity in
 * front. HR, distance and calories must show a value (not "--") within 30 s; location within
 * 30 s. Speed is computed from the location fixes (SPEED is not a SOCCER capability here): if the
 * synthetic location does not move, "--" is accepted and reported as `speed=--(location static)`.
 * The HR-permission-removed case ("--") is the host-driven `hr-denied` phase
 * ([futbol.wear.phased.HrDeniedAssertTest]): a revoke inside this process would kill the runner.
 */
@RunWith(AndroidJUnit4::class)
class SyntheticExerciseTest {
    private lateinit var scenario: ActivityScenario<MainActivity>
    private lateinit var bound: Emu.Bound
    private val s get() = bound.service

    @Before fun setUp() {
        Emu.grantAll()
        Emu.awaitNoService()
        DemoMode.requested = false
        scenario = Emu.launch()
        bound = Emu.bind()
        assertNull("demo ports in a real Match test", DemoMode.current)
    }

    @After fun tearDown() {
        runCatching { Emu.endAndDiscard(s) }
        bound.unbind()
        scenario.close()
    }

    private fun page() = (s.state.value?.view as? WearView)?.dataPage

    @Test fun syntheticDataWithin30s() {
        Emu.startThroughGate(s)
        val t0 = android.os.SystemClock.elapsedRealtime()
        val ok = Emu.waitFor(30_000) {
            val m = s.controller.snapshot()
            m.hr != null && m.distanceM != null && m.calories != null && m.gps != GpsQuality.NONE
        }
        val m = Emu.onMain { s.controller.snapshot() }
        val p = Emu.onMain { page() } ?: error("no data page while Playing")
        Emu.result("synthetic.within_ms", if (ok) android.os.SystemClock.elapsedRealtime() - t0 else "timeout")
        Emu.result("synthetic.hr", if (m.hr != null) "value" else "--")
        Emu.result("synthetic.distance", if (m.distanceM != null) "value" else "--")
        Emu.result("synthetic.calories", if (m.calories != null) "value" else "--")
        Emu.result("synthetic.gps", m.gps)
        assertTrue("HR, distance, calories and a location fix not all within 30 s: $m", ok)
        assertEquals(MatchState.Id.PLAYING, Emu.state(s))
        assertNotEquals(Format.NO_VALUE, p.primary.hrText)
        assertTrue("distance shows --", !p.primary.distanceText.startsWith(Format.NO_VALUE))
        assertNotEquals(Format.NO_VALUE, p.secondary.caloriesText)
        // Speed: computed from location; give it 10 s more of fixes.
        val moved = Emu.waitFor(10_000) { s.controller.snapshot().speedMps != null }
        val speedText = Emu.onMain { page()?.secondary?.speedText }
        if (moved) {
            Emu.result("synthetic.speed", "value")
            assertNotEquals(Format.NO_VALUE, speedText)
        } else {
            Emu.result("synthetic.speed", "--(location static)")
            Emu.note("speed is computed from location and the synthetic location did not move: '--' accepted")
            assertEquals(Format.NO_VALUE, speedText)
        }
    }
}
