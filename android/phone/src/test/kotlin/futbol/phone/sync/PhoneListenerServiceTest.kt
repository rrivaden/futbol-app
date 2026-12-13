package futbol.phone.sync

import android.app.Application
import android.os.Looper
import futbol.phone.Fixtures
import futbol.phone.PhoneSyncContract
import futbol.phone.TestLogger
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

// Task 6.2, plan D1: the listener's callback thread hands the intake to the main looper through
// HandlerMainRunner, returns only after the ack and the delete, and on a latch timeout sends and
// deletes nothing. The callback thread is a plain thread here; DataEventBuffer cannot be built in
// a JVM test, so PhoneListenerService itself is the thin shell over this processor.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class PhoneListenerServiceTest {
    private val regulation = Fixtures.matchRecord("valid-regulation")
    private val id = "5e1d0c4a-0000-4000-8000-000000000001"
    private val log = TestLogger()
    private val rig = SyncRig()
    private val store = MatchStore(rig.io, log)

    private fun processor(timeoutMs: Long, onIntake: () -> Unit = {}): MatchSyncProcessor {
        val intake = MatchIntake(store, log)
        val spy = object : MainRunner {
            val real = HandlerMainRunner()
            override fun <T : Any> call(timeoutMs: Long, block: () -> T): T? = real.call(timeoutMs) { onIntake(); block() }
        }
        return MatchSyncProcessor(intake, rig.messages, rig.data, { rig.queue }, spy, log, timeoutMs)
    }

    @Test
    fun intakeRunsOnTheMainLooperAndProcessReturnsAfterAckAndDelete() {
        var onMain = false
        val p = processor(10_000) { onMain = Looper.myLooper() == Looper.getMainLooper() }
        var eventsAtReturn: List<String>? = null
        val callback = Thread {
            p.process(FakeMatchItem(PhoneSyncContract.matchPath(id), regulation))
            eventsAtReturn = ArrayList(rig.events)
        }
        callback.start()
        val deadline = System.currentTimeMillis() + 10_000
        while (callback.isAlive && System.currentTimeMillis() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        callback.join(1_000)
        assertTrue(onMain)
        assertEquals(
            listOf("write $id.json", "write $id.health", "send ${PhoneSyncContract.ackPath(id)}", "delete", "enqueue"),
            eventsAtReturn,
        )
    }

    @Test
    fun mainLooperBlockedGivesNoAckAndNoDelete() {
        val p = processor(200)
        val callback = Thread { p.process(FakeMatchItem(PhoneSyncContract.matchPath(id), regulation)) }
        callback.start()
        callback.join(5_000) // the main looper is not idled: the posted intake cannot run
        assertFalse(callback.isAlive)
        assertTrue(rig.sent.isEmpty())
        assertTrue(rig.deleted.isEmpty())
        assertTrue(log.lines.any { it.startsWith("W/") && it.contains("main timeout") })
        // The late main-thread step may still store the record; the watch's re-put then takes the
        // duplicate path and is acked.
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(store.has(id))
        assertEquals(HealthState.PENDING_NEW, store.healthState(id))
        assertTrue(rig.sent.isEmpty())
    }
}
