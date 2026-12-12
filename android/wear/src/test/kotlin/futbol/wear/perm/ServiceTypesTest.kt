package futbol.wear.perm

import android.Manifest
import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
import futbol.wear.StartBlock
import futbol.wear.StartGate
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Requirements 4.1, 4.2, 7.9: foreground-service types from the granted set (API 35 and 36). */
class ServiceTypesTest {
    private val health = FOREGROUND_SERVICE_TYPE_HEALTH
    private val location = FOREGROUND_SERVICE_TYPE_LOCATION

    @Test
    fun everyCombinationAtApi35And36() {
        assertEquals(32, ALL_COMBOS.size)
        for (c in ALL_COMBOS) {
            var want = 0
            if (c.ar || c.hr) want = want or health
            if (c.fine || c.coarse) want = want or location
            assertEquals("$c", want, ServiceTypes.forGranted(c.granted))
        }
    }

    @Test
    fun noneIsEmptyAndTheGateBlocksWithPermissions() = runBlocking {
        for (sdk in SDKS) {
            val none = Granted(sdk, emptySet())
            assertEquals(0, ServiceTypes.forGranted(none))
            assertEquals(StartBlock.PERMISSIONS, StartGate { none }.check())
        }
    }

    @Test
    fun coarseOnlyKeepsTheLocationType() {
        for (sdk in SDKS) {
            assertEquals(location, ServiceTypes.forGranted(Granted(sdk, setOf(Manifest.permission.ACCESS_COARSE_LOCATION))))
        }
    }

    @Test
    fun bodySensorsOnApi36DoesNotGiveTheHealthType() {
        assertEquals(0, ServiceTypes.forGranted(Granted(36, setOf(Manifest.permission.BODY_SENSORS))))
        assertEquals(health, ServiceTypes.forGranted(Granted(35, setOf(Manifest.permission.BODY_SENSORS))))
        assertEquals(0, ServiceTypes.forGranted(Granted(35, setOf(READ_HEART_RATE))))
        assertEquals(health, ServiceTypes.forGranted(Granted(36, setOf(READ_HEART_RATE))))
    }

    @Test
    fun postNotificationsAloneDoesNotLetTheMatchStart() = runBlocking {
        val g = Granted(36, setOf(Manifest.permission.POST_NOTIFICATIONS))
        assertEquals(0, ServiceTypes.forGranted(g))
        assertEquals(StartBlock.PERMISSIONS, StartGate { g }.check())
    }

    @Test
    fun anyServiceTypePassesThePermissionPartOfTheGate() = runBlocking {
        for (c in ALL_COMBOS.filter { it.ar || it.hr || it.fine || it.coarse }) {
            assertNull("$c", StartGate { c.granted }.check())
        }
    }
}
