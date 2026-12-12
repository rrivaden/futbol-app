package futbol.wear
import android.Manifest
import androidx.health.services.client.data.DataType
import futbol.core.Logger
import futbol.wear.health.FakeGateway
import futbol.wear.health.Tracked
import futbol.wear.perm.Granted
import futbol.wear.perm.READ_HEART_RATE
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
/**
 * Requirements 7.1, 7.9, 7.10, 7.11 (design "Start gate"): each block, the order, the throw and
 * timeout cases (W, check passes), null when everything is granted, and the capability cache
 * `HsRecorder.create()` reads. Robolectric only so the DataType constants load.
 */
@RunWith(RobolectricTestRunner::class)
class StartGateTest {
    private class ListLog : Logger {
        val lines = mutableListOf<String>()
        override fun e(tag: String, msg: String) { lines += "E $tag: $msg" }
        override fun w(tag: String, msg: String) { lines += "W $tag: $msg" }
        override fun i(tag: String, msg: String) { lines += "I $tag: $msg" }
        override fun d(tag: String, msg: String) { lines += "D $tag: $msg" }
    }
    private val log = ListLog()
    private val gw = FakeGateway()
    private val cache = GateCache()
    private val soccer = setOf<DataType<*, *>>(
        DataType.HEART_RATE_BPM, DataType.HEART_RATE_BPM_STATS, DataType.LOCATION,
        DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL, DataType.STEPS_TOTAL,
    )
    private val all = Granted(36, setOf(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
    /** COARSE only: a location service type, but no data type (LOCATION needs FINE). */
    private val coarseOnly = Granted(36, setOf(Manifest.permission.ACCESS_COARSE_LOCATION))
    private fun gate(g: Granted, timeoutMs: Long = StartGate.TIMEOUT_MS) = StartGate({ g }, gw, cache, log, timeoutMs)
    @Test
    fun allGrantedPassesAndCachesCapabilities() = runBlocking {
        gw.capabilities = { soccer }
        assertNull(gate(all).check())
        assertEquals(soccer, cache.supported)
        assertEquals(all, cache.granted)
        assertTrue(log.lines.none { it.startsWith("W") })
    }
    @Test
    fun emptyServiceTypesBlockWithoutHealthServicesCalls() = runBlocking {
        gw.tracked = { Tracked.OTHER_APP }
        assertEquals(StartBlock.PERMISSIONS, gate(Granted(36, emptySet())).check())
        assertEquals(0, gw.capabilityCalls)
        assertEquals(0, gw.trackedCalls)
    }
    @Test
    fun emptyDataTypesBlock() = runBlocking {
        gw.capabilities = { soccer }
        assertEquals(StartBlock.PERMISSIONS, gate(coarseOnly).check())
        // A granted BODY_SENSORS does not count for heart rate on API 36.
        assertEquals(StartBlock.PERMISSIONS, gate(Granted(36, setOf(Manifest.permission.BODY_SENSORS))).check())
    }
    @Test
    fun otherWorkoutBlocks() = runBlocking {
        gw.capabilities = { soccer }
        gw.tracked = { Tracked.OTHER_APP }
        assertEquals(StartBlock.OTHER_WORKOUT, gate(all).check())
        gw.tracked = { Tracked.OWNED }
        assertNull(gate(all).check())
    }
    @Test
    fun permissionsComeBeforeOtherWorkout() = runBlocking {
        gw.capabilities = { soccer }
        gw.tracked = { Tracked.OTHER_APP }
        assertEquals(StartBlock.PERMISSIONS, gate(coarseOnly).check())
        assertEquals(0, gw.trackedCalls)
    }
    @Test
    fun capabilityThrowPassesThatCheckWithW() = runBlocking {
        gw.capabilities = { throw IllegalStateException("binder") }
        assertNull(gate(coarseOnly).check()) // the data-type check is skipped
        assertNull(cache.supported) // so create() refuses: "Can't start"
        assertTrue(log.lines.any { it.startsWith("W StartGate: capabilities") })
        gw.tracked = { Tracked.OTHER_APP } // the next check still runs
        assertEquals(StartBlock.OTHER_WORKOUT, gate(all).check())
    }
    @Test
    fun currentExerciseThrowPassesWithW() = runBlocking {
        gw.capabilities = { soccer }
        gw.tracked = { throw RuntimeException("remote") }
        assertNull(gate(all).check())
        assertTrue(log.lines.any { it.startsWith("W StartGate: current exercise") })
    }
    @Test
    fun timeoutsPassWithW() = runBlocking {
        assertEquals(5_000L, StartGate.TIMEOUT_MS)
        gw.capabilities = { awaitCancellation() }
        gw.tracked = { awaitCancellation() }
        assertNull(gate(all, timeoutMs = 50).check())
        assertNull(cache.supported)
        assertTrue(log.lines.any { it == "W StartGate: capabilities check timed out, passing" })
        assertTrue(log.lines.any { it == "W StartGate: current exercise check timed out, passing" })
    }
}
