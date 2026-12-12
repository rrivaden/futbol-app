package futbol.wear.perm

import android.Manifest
import androidx.health.services.client.data.DataType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * Requirements 7.1, 7.9: `DataTypes.forConfig` per the S4 table for every combination at API 35
 * and 36 (Robolectric only so the Health Services DataType constants load).
 */
@RunWith(RobolectricTestRunner::class)
class DataTypesTest {
    private val hrTypes = setOf<DataType<*, *>>(DataType.HEART_RATE_BPM, DataType.HEART_RATE_BPM_STATS)
    private val arTypes = setOf<DataType<*, *>>(DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL)
    private val speedTypes = setOf<DataType<*, *>>(DataType.SPEED, DataType.SPEED_STATS)

    /** The SOCCER capabilities S4 saw on API 37 (no SPEED) plus a type the app never asks for. */
    private val s4Soccer = hrTypes + arTypes + DataType.LOCATION + DataType.STEPS_TOTAL

    @Test
    fun everyCombinationAtApi35And36() {
        for (c in ALL_COMBOS) {
            val want = buildSet<DataType<*, *>> {
                if (c.hr) addAll(hrTypes)
                if (c.ar) addAll(arTypes)
                if (c.fine) add(DataType.LOCATION)
            }
            val got = DataTypes.forConfig(s4Soccer, c.granted)
            assertEquals("$c", want, got)
            assertEquals("$c gps", c.fine, DataTypes.gpsEnabled(got, c.granted))
        }
    }

    @Test
    fun noneGivesNoTypes() {
        for (sdk in SDKS) assertTrue(DataTypes.forConfig(s4Soccer, Granted(sdk, emptySet())).isEmpty())
    }

    @Test
    fun coarseOnlyGivesNoLocationAndNoGps() {
        for (sdk in SDKS) {
            val g = Granted(sdk, setOf(Manifest.permission.ACCESS_COARSE_LOCATION))
            val types = DataTypes.forConfig(s4Soccer, g)
            assertTrue(types.isEmpty())
            assertFalse(DataTypes.gpsEnabled(setOf(DataType.LOCATION), g))
        }
    }

    @Test
    fun heartRateNeedsReadHeartRateOn36AndBodySensorsOn35() {
        assertTrue(DataTypes.forConfig(s4Soccer, Granted(36, setOf(Manifest.permission.BODY_SENSORS))).isEmpty())
        assertTrue(DataTypes.forConfig(s4Soccer, Granted(35, setOf(READ_HEART_RATE))).isEmpty())
        assertEquals(hrTypes, DataTypes.forConfig(s4Soccer, Granted(36, setOf(READ_HEART_RATE))))
        assertEquals(hrTypes, DataTypes.forConfig(s4Soccer, Granted(35, setOf(Manifest.permission.BODY_SENSORS))))
    }

    @Test
    fun onlySupportedTypesAreConfiguredAndSpeedFollowsActivityRecognition() {
        val all = ALL_COMBOS.last { it.sdk == 36 }.granted
        assertEquals(setOf<DataType<*, *>>(DataType.LOCATION), DataTypes.forConfig(setOf(DataType.LOCATION), all))
        val withSpeed = s4Soccer + speedTypes
        assertEquals(hrTypes + arTypes + speedTypes + DataType.LOCATION, DataTypes.forConfig(withSpeed, all))
        val noAr = Granted(36, all.perms - Manifest.permission.ACTIVITY_RECOGNITION)
        assertTrue(DataTypes.forConfig(withSpeed, noAr).none { it in speedTypes || it in arTypes })
    }

    @Test
    fun gpsNeedsLocationConfigured() {
        val fine = Granted(36, setOf(Manifest.permission.ACCESS_FINE_LOCATION))
        assertFalse(DataTypes.gpsEnabled(emptySet(), fine))
        assertTrue(DataTypes.gpsEnabled(setOf(DataType.LOCATION), fine))
    }
}
