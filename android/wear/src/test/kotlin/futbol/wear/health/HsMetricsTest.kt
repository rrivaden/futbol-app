package futbol.wear.health

import futbol.core.GpsQuality
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * Requirements 5.3 (elapsed time), 7.3 (metrics) and the S4 speed outcome (phase 5 plan §6
 * "5.2"): every validation rule, stats vs own HR accumulators, both speed paths and the
 * Stop → 60 s wait → Resume script.
 */
@RunWith(RobolectricTestRunner::class)
class HsMetricsTest {
    private val time = FakeTime()
    private val log = ListLog()
    private val m = HsMetrics(time, log).apply { configure(nativeSpeed = false) }

    @Test
    fun beforeKickoffEverythingIsNull() {
        val s = m.read()
        assertNull(s.elapsedTimeMs); assertNull(s.timerTimeMs); assertNull(s.hr); assertNull(s.speedMps)
        assertEquals(GpsQuality.NONE, s.gps)
    }

    @Test
    fun stopWait60sResumeScript() {
        m.markStarted()
        m.onUpdate(HsUpdate(activeDurationMs = 0, checkpointEpochMs = time.epoch, active = true))
        time.advance(30_000)
        assertEquals(30_000L, m.read().elapsedTimeMs); assertEquals(30_000L, m.read().timerTimeMs)
        // Stop: the exercise pauses with 30 s of active duration.
        m.onUpdate(HsUpdate(activeDurationMs = 30_000, checkpointEpochMs = time.epoch, active = false))
        time.advance(60_000)
        assertEquals(90_000L, m.read().elapsedTimeMs)
        assertEquals(30_000L, m.read().timerTimeMs)
        // Resume: start() again keeps the first origin.
        m.markStarted()
        m.onUpdate(HsUpdate(activeDurationMs = 30_000, checkpointEpochMs = time.epoch, active = true))
        time.advance(10_000)
        assertEquals(100_000L, m.read().elapsedTimeMs)
        assertEquals(40_000L, m.read().timerTimeMs)
    }

    @Test
    fun heartRateValidationAndOwnAccumulators() {
        m.onUpdate(HsUpdate(hrSamples = listOf(100.0, 151.0)))
        assertEquals(151, m.read().hr)
        assertEquals(126, m.read().avgHr) // (100 + 151) / 2 = 125.5 rounds half up
        assertEquals(151, m.read().maxHr)
        assertEquals(true, m.read().hrSensorOk)
        m.onUpdate(HsUpdate(hrSamples = listOf(19.0)))
        assertNull(m.read().hr)
        m.onUpdate(HsUpdate(hrSamples = listOf(251.0)))
        assertNull(m.read().hr)
        m.onUpdate(HsUpdate(hrSamples = listOf(20.0)))
        assertEquals(20, m.read().hr)
        assertEquals(90, m.read().avgHr) // rejected samples are not accumulated: (100+151+20)/3
        assertTrue(log.lines.any { it.startsWith("D HsMetrics: hr 19.0") })
    }

    @Test
    fun statsWinOverOwnAccumulatorsWhenOffered() {
        m.onUpdate(HsUpdate(hrSamples = listOf(100.0), hrAvg = 140.4, hrMax = 180.0))
        assertEquals(140, m.read().avgHr); assertEquals(180, m.read().maxHr)
        m.onUpdate(HsUpdate(hrAvg = 300.0, hrMax = 10.0)) // invalid stats keep the last valid ones
        assertEquals(140, m.read().avgHr); assertEquals(180, m.read().maxHr)
    }

    @Test
    fun distanceAndCaloriesValidation() {
        m.onUpdate(HsUpdate(distanceTotalM = 100.0, caloriesTotal = 12.6))
        assertEquals(100.0, m.read().distanceM!!, 0.0); assertEquals(13, m.read().calories)
        m.onUpdate(HsUpdate(distanceTotalM = 90.0)) // decrease keeps the previous value
        assertEquals(100.0, m.read().distanceM!!, 0.0)
        m.onUpdate(HsUpdate(distanceTotalM = -1.0))
        assertEquals(100.0, m.read().distanceM!!, 0.0)
        m.onUpdate(HsUpdate(distanceTotalM = 150.0, caloriesTotal = -1.0))
        assertEquals(150.0, m.read().distanceM!!, 0.0); assertNull(m.read().calories)
    }

    @Test
    fun nativeSpeedPathWhenOffered() {
        m.configure(nativeSpeed = true)
        m.onUpdate(HsUpdate(speedSamples = listOf(3.0, 4.5), fixes = listOf(fix(0, 0.0), fix(1000, 9.0))))
        assertEquals(4.5, m.read().speedMps!!, 1e-9) // native sample, not the 9 m/s fixes
        assertEquals(4.5, m.read().maxSpeedMps!!, 1e-9)
        m.onUpdate(HsUpdate(speedSamples = listOf(16.0)))
        assertNull(m.read().speedMps)
        m.onUpdate(HsUpdate(speedSamples = listOf(2.0), speedMax = 6.0))
        assertEquals(2.0, m.read().speedMps!!, 1e-9); assertEquals(6.0, m.read().maxSpeedMps!!, 1e-9)
    }

    @Test
    fun locationFallbackPath() {
        m.onUpdate(HsUpdate(fixes = listOf(fix(0, 0.0))))
        assertNull(m.read().speedMps) // one fix gives no pair
        m.onUpdate(HsUpdate(fixes = listOf(fix(2000, 8.0), fix(3000, 13.0))))
        assertEquals(5.0, m.read().speedMps!!, 0.01)
        assertEquals(5.0, m.read().maxSpeedMps!!, 0.01)
        // Δt over 5 s → null.
        m.onUpdate(HsUpdate(fixes = listOf(fix(8001, 20.0))))
        assertNull(m.read().speedMps)
        // Accuracy over 50 m on either fix → null, and the bad fix breaks the next pair too.
        m.onUpdate(HsUpdate(fixes = listOf(fix(9000, 22.0, acc = 51.0))))
        assertNull(m.read().speedMps)
        m.onUpdate(HsUpdate(fixes = listOf(fix(10_000, 24.0))))
        assertNull(m.read().speedMps)
        m.onUpdate(HsUpdate(fixes = listOf(fix(11_000, 27.0))))
        assertEquals(3.0, m.read().speedMps!!, 0.01)
        // Over 15 m/s → null; max keeps the accepted samples only.
        m.onUpdate(HsUpdate(fixes = listOf(fix(12_000, 47.0))))
        assertNull(m.read().speedMps)
        assertEquals(5.0, m.read().maxSpeedMps!!, 0.01)
        // Unknown accuracy → null.
        m.onUpdate(HsUpdate(fixes = listOf(fix(13_000, 49.0, acc = null))))
        assertNull(m.read().speedMps)
    }

    @Test
    fun availabilityMapsToGpsQualityAndHrStatus() {
        m.onLocation(LocationState.OK); assertEquals(GpsQuality.OK, m.read().gps)
        m.onLocation(LocationState.WEAK); assertEquals(GpsQuality.WEAK, m.read().gps)
        m.onLocation(LocationState.NONE); assertEquals(GpsQuality.NONE, m.read().gps)
        m.onUpdate(HsUpdate(hrSamples = listOf(120.0)))
        m.onHr(HrState.UNAVAILABLE)
        assertEquals(false, m.read().hrSensorOk); assertNull(m.read().hr)
        m.onHr(HrState.UNKNOWN); assertNull(m.read().hrSensorOk)
    }

    @Test
    fun configureClearsThePreviousMatch() {
        m.markStarted()
        m.onUpdate(HsUpdate(hrSamples = listOf(120.0), distanceTotalM = 500.0))
        m.configure(nativeSpeed = false)
        val s = m.read()
        assertNull(s.elapsedTimeMs); assertNull(s.hr); assertNull(s.avgHr); assertNull(s.distanceM)
    }
}
