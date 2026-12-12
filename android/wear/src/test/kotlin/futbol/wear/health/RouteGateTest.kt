package futbol.wear.health

import futbol.core.record.RoutePoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Requirement 7.3 route items and the S4 speed order (phase 5 plan §6 "5.2"): gate on/off, speed paths. */
@RunWith(RobolectricTestRunner::class)
class RouteGateTest {
    private val prepares = mutableListOf<Pair<Boolean, Boolean>>()
    private var prepareThrows = false
    private val log = ListLog()
    private val points = mutableListOf<RoutePoint>()
    private var owned = true
    private val gate = RouteGate({ g, h -> if (prepareThrows) throw IllegalStateException("no client"); prepares += g to h }, { owned }, { points += it }, log)

    @Test
    fun closedGateRecordsNothingAndOpenGateRecordsValidFixes() {
        gate.onUpdate(HsUpdate(fixes = listOf(fix(0, 0.0))))
        assertTrue(points.isEmpty())
        gate.enable()
        gate.onUpdate(HsUpdate(fixes = listOf(fix(1000, 0.0), fix(2000, 4.0), fix(3000, 8.0, acc = 60.0), fix(4000, 12.0))))
        assertEquals(3, points.size) // the 60 m fix is dropped
        assertNull(points[0].speedMps) // first fix after opening has no pair
        assertEquals(4.0, points[1].speedMps!!, 0.01)
        assertNull(points[2].speedMps) // its predecessor was the dropped bad fix
        assertEquals(5.0, points[1].accuracyM!!, 0.0)
        assertEquals(1_700_000_002_000L, points[1].epochMs)
        gate.disable()
        gate.onUpdate(HsUpdate(fixes = listOf(fix(5000, 16.0))))
        assertEquals(3, points.size)
    }

    @Test
    fun fixesMoreThan5sApartGiveNullSpeed() {
        gate.enable()
        gate.onUpdate(HsUpdate(fixes = listOf(fix(0, 0.0), fix(5001, 10.0), fix(10_001, 20.0))))
        assertNull(points[1].speedMps)
        assertEquals(2.0, points[2].speedMps!!, 0.01)
    }

    @Test
    fun nativeSpeedWhenOffered() {
        gate.configure(nativeSpeed = true)
        gate.enable()
        gate.onUpdate(HsUpdate(speedSamples = listOf(3.25), fixes = listOf(fix(0, 0.0), fix(1000, 9.0))))
        assertEquals(3.25, points[0].speedMps!!, 1e-9)
        assertEquals(3.25, points[1].speedMps!!, 1e-9)
        gate.onUpdate(HsUpdate(speedSamples = listOf(20.0), fixes = listOf(fix(2000, 10.0))))
        assertNull(points[2].speedMps)
    }

    @Test
    fun enableWithoutOwnedExerciseOnlyCaches() {
        owned = false
        gate.enable()
        assertFalse(gate.open); assertTrue(gate.wanted)
        gate.onUpdate(HsUpdate(fixes = listOf(fix(0, 0.0))))
        assertTrue(points.isEmpty())
        gate.disable()
        assertFalse(gate.wanted)
    }

    @Test
    fun warmUpCallsPrepareAndSurvivesAThrow() {
        gate.warmUp(gps = true, hr = false)
        assertEquals(listOf(true to false), prepares)
        prepareThrows = true
        gate.warmUp(gps = true, hr = true)
        assertTrue(log.lines.any { it.startsWith("W RouteGate: prepare failed") })
    }
}
