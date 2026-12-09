package futbol.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

// Port of garmin/test/HrZonesTest.mc (task 3.6), plus fromMaxHr examples pinned by the
// hr-zones-max-hr-01 vector in shared/vectors/periods-format.json (design Property 5).
class HrZonesTest {
    @Test
    fun hrZonesExamples() {
        val zones = listOf(100, 120, 140, 160, 180, 200)
        val hrs = listOf(99, 100, 110, 120, 121, 140, 159, 160, 180, 181, 200, 230)
        val expected = listOf(null, 1, 1, 1, 2, 2, 3, 3, 4, 5, 5, 5)
        hrs.forEachIndexed { i, hr -> assertEquals(expected[i], HrZones.zoneFor(hr, zones), "hr $hr") }
    }

    @Test
    fun hrZonesNullAndInvalid() {
        val zones = listOf(100, 120, 140, 160, 180, 200)
        assertNull(HrZones.zoneFor(null, zones))
        assertNull(HrZones.zoneFor(150, null))
        assertNull(HrZones.zoneFor(150, listOf(100, 120, 140, 160, 180)))
        assertNull(HrZones.zoneFor(150, listOf(100, 120, 140, 160, 180, 200, 220)))
        assertNull(HrZones.zoneFor(150, listOf(100, 140, 120, 160, 180, 200)))
        // Equal neighbours are accepted; a boundary hr takes the lowest zone.
        assertEquals(1, HrZones.zoneFor(120, listOf(100, 120, 120, 160, 180, 200)))
    }

    @Test
    fun fromMaxHrVectorBounds() {
        assertEquals(listOf(50, 60, 70, 80, 90, 100), HrZones.fromMaxHr(100))
        assertEquals(listOf(93, 111, 130, 148, 167, 185), HrZones.fromMaxHr(185))
        assertEquals(listOf(115, 138, 161, 184, 207, 230), HrZones.fromMaxHr(230))
        val z185 = HrZones.fromMaxHr(185)
        assertNull(HrZones.zoneFor(92, z185))
        assertEquals(1, HrZones.zoneFor(111, z185))
        assertEquals(2, HrZones.zoneFor(112, z185))
        assertEquals(5, HrZones.zoneFor(186, z185))
    }

    @Test
    fun fromMaxHrOutsideSettingRange() {
        assertNull(HrZones.fromMaxHr(99))
        assertNull(HrZones.fromMaxHr(231))
        assertNull(HrZones.fromMaxHr(0))
    }
}
