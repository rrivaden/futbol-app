package futbol.wear.demo
import android.Manifest
import futbol.core.MatchState
import futbol.wear.MatchService
import futbol.wear.WearPortsFactory
import futbol.wear.perm.Granted
import futbol.wear.perm.READ_HEART_RATE
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
/**
 * Requirement 13.5 (task 5.8): MatchService built from the debug manifest in demo mode gets the
 * demo ports, and the full `tour` script (from the debug assets) runs to the end with every
 * expectation met and the vector's `final` (PreMatch, recorder calls, facts) reached, with no
 * GPS or recording left on.
 */
@RunWith(RobolectricTestRunner::class)
class TourScriptTest {
    private val all = Granted(36, setOf(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
    @Before fun demoOn() { WearPortsFactory.testOverride = null; DemoMode.requested = true }
    @After fun demoOff() { DemoMode.requested = false; DemoMode.current = null }
    @Test
    fun fullTourEndsWhereTheVectorsFinalSays() {
        val s = Robolectric.buildService(MatchService::class.java).create().get()
        val ports = DemoMode.current
        assertNotNull("demo ports from the debug manifest factory", ports)
        ports!!
        val script = DemoPorts.script(RuntimeEnvironment.getApplication())
        assertEquals(47, script.steps.size)
        val mismatches = ArrayList<String>()
        val runner = TourRunner(script, { s.controller }, ports, kickoff = { assertTrue(s.startMatch(all)) }, mismatch = { mismatches += it })
        runner.runAll()
        runner.checkFinal()
        assertEquals(emptyList<String>(), mismatches)
        assertTrue(runner.done)
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertEquals(listOf("create", "start", "addLap", "addLap", "addLap", "stop", "save"), ports.demoRecorder.calls)
        assertFalse(ports.gps.enabled)
        assertFalse(ports.demoRecorder.isRecording())
        assertFalse(s.isForeground)
        assertEquals(1, ports.alertLog.shootoutDecided)
        // The demo clock is the script's: 1096 s of tour, not real time.
        assertEquals(1_096_000L, ports.time.scriptMs)
    }
    @Test
    fun withoutTheExtraTheDebugFactoryGivesTheReleasePorts() {
        DemoMode.requested = false
        val s = Robolectric.buildService(MatchService::class.java).create().get()
        assertEquals(null, DemoMode.current)
        assertFalse(s.startMatch(all)) // release recorder, unbound in JVM tests: "Can't start"
        assertSame(MatchState.Id.PRE_MATCH, s.controller.getState())
    }
}
