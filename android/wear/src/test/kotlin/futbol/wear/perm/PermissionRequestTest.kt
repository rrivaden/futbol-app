package futbol.wear.perm

import android.Manifest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Requirements 7.9, 15.3: the runtime request list and the gate's permissions per SDK level. */
class PermissionRequestTest {
    @Test
    fun api36AsksForReadHeartRateNotBodySensors() {
        assertEquals(
            listOf(
                READ_HEART_RATE,
                Manifest.permission.ACTIVITY_RECOGNITION,
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
                Manifest.permission.POST_NOTIFICATIONS,
            ),
            Permissions.requestList(36),
        )
    }

    @Test
    fun api33To35AskForBodySensors() {
        for (sdk in 33..35) {
            val l = Permissions.requestList(sdk)
            assertTrue(Manifest.permission.BODY_SENSORS in l)
            assertFalse(READ_HEART_RATE in l)
        }
    }

    @Test
    fun coarseIsAlwaysRequestedWithFine() {
        for (sdk in 33..37) {
            val l = Permissions.requestList(sdk)
            assertTrue(Manifest.permission.ACCESS_FINE_LOCATION in l && Manifest.permission.ACCESS_COARSE_LOCATION in l)
        }
    }

    @Test
    fun postNotificationsIsRequestedButNotPartOfTheGate() {
        for (sdk in SDKS) {
            assertTrue(Manifest.permission.POST_NOTIFICATIONS in Permissions.requestList(sdk))
            assertFalse(Manifest.permission.POST_NOTIFICATIONS in Permissions.gatePermissions(sdk))
        }
    }

    @Test
    fun logicalHeartRateFollowsTheSdkLevel() {
        assertTrue(Granted(35, setOf(Manifest.permission.BODY_SENSORS)).heartRate)
        assertFalse(Granted(36, setOf(Manifest.permission.BODY_SENSORS)).heartRate)
        assertTrue(Granted(36, setOf(READ_HEART_RATE)).heartRate)
        assertFalse(Granted(35, setOf(READ_HEART_RATE)).heartRate)
    }
}
