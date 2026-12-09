package futbol.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertNull
import kotlin.test.assertTrue

// Port of garmin/test/UnitsTest.mc (task 3.4 sanity checks).
class UnitsTest {
    private fun near(a: Double?, b: Double): Boolean = a != null && abs(a - b) <= 1e-4 * abs(b) + 1e-6

    @Test
    fun unitsSanityTest() {
        assertTrue(near(Units.distance(1500.0, UnitSystem.METRIC), 1.5))
        assertTrue(near(Units.distance(1609.344, UnitSystem.STATUTE), 1.0))
        assertTrue(near(Units.speed(10.0, UnitSystem.METRIC), 36.0))
        assertTrue(near(Units.speed(1.0, UnitSystem.STATUTE), 2.2369363))
        assertTrue(near(Units.distance(0.0, UnitSystem.METRIC), 0.0))
        assertNull(Units.distance(null, UnitSystem.METRIC))
        assertNull(Units.distance(null, UnitSystem.STATUTE))
        assertNull(Units.speed(null, UnitSystem.METRIC))
        assertNull(Units.speed(null, UnitSystem.STATUTE))
    }
}
