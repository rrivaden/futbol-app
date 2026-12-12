package futbol.wear.demo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
/** Demo metrics from the debug assets: HR from match-hr.csv, distance and speed from pitch-loop.gpx. */
@RunWith(RobolectricTestRunner::class)
class DemoMetricsTest {
    private val ctx = RuntimeEnvironment.getApplication()
    private val trace = DemoTrace.parse(DemoPorts.asset(ctx, "match-hr.csv"), DemoPorts.asset(ctx, "pitch-loop.gpx"))
    @Test
    fun fixturesParse() {
        assertEquals(7201, trace.hr.size)
        assertEquals(66, trace.hrAt(0))
        assertEquals(901, trace.cumDistM.size)
        // 11 laps around a 105 x 68 m pitch, 2 m inside the lines: roughly 11 x 320 m.
        assertTrue("loop ${trace.loopM}", trace.loopM in 3000.0..3800.0)
    }
    @Test
    fun speedComesFromConsecutivePointsAndDistanceKeepsGrowingPastOneLoop() {
        for (s in 1L..2000L) {
            val v = trace.speedAt(s)
            assertTrue("speed $v at $s", v in 0.0..9.0)
            assertEquals(trace.distanceAt(s) - trace.distanceAt(s - 1), v, 1e-9)
        }
        assertEquals(trace.loopM + trace.distanceAt(10), trace.distanceAt(910), 1e-6)
        val mean = trace.distanceAt(900) / 900
        assertTrue("mean $mean", mean in 3.5..4.3)
    }
    @Test
    fun metricsPlayBackFromTheFirstStartOnTheScriptClock() {
        val time = DemoTime(1_000, 0)
        var started: Long? = null
        var gps = false
        val m = DemoMetrics(time, trace, { started }, { gps })
        assertNull(m.read().distanceM)
        started = time.nowMs(); gps = true
        time.advanceTo(60_000)
        val r = m.read()
        assertEquals(60_000L, r.elapsedTimeMs)
        assertEquals(trace.distanceAt(60), r.distanceM!!, 1e-9)
        assertEquals(trace.hrAt(60), r.hr)
        assertEquals(futbol.core.GpsQuality.OK, r.gps)
    }
}
