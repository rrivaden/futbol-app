package futbol.wear

import android.Manifest
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Looper
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchFacts
import futbol.core.MatchState
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.wear.perm.Granted
import futbol.wear.perm.READ_HEART_RATE
import futbol.wear.platform.AndroidTime
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import java.time.Duration
import java.io.File
import java.util.UUID
import futbol.wear.sync.FakeDataLayer
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import futbol.wear.sync.SyncContract
import futbol.wear.sync.SyncLog
import org.robolectric.RuntimeEnvironment

/**
 * Requirements 4.1, 4.2, 7.9: MatchService owns the controller, is START_STICKY, goes foreground
 * only at a permitted kickoff and leaves it when Save completes; the tick runs on the main looper.
 */
@RunWith(RobolectricTestRunner::class)
class MatchServiceTest {
    private class FakeRecorder(val createOk: Boolean) : RecorderPort {
        var saves = 0
        override fun create(spec: FieldSpec) = createOk
        override fun start() = Unit
        override fun stop() = Unit
        override fun addLap() = Unit
        override fun updateFacts(facts: MatchFacts) = Unit
        override fun save(): Boolean { saves++; return true }
        override fun discard() = true
        override fun isRecording() = false
    }

    private class Ports(override val recorder: RecorderPort) : WearPorts {
        override val metrics = object : MetricsPort { override fun read() = MetricsSnapshot() }
        override val gps = object : GpsPort { override fun enable() = Unit; override fun disable() = Unit }
        override val alerts = object : AlertPort {
            override fun endOfHalf() = Unit
            override fun goalTick() = Unit
            override fun shootoutDecided() = Unit
            override fun sideline(on: Boolean) = Unit
        }
        override val time: TimeSource = AndroidTime
        override val store = object : KeyValueStore {
            override fun get(key: String): Stored? = null
            override fun set(key: String, value: Stored) = true
        }
        override val journal = object : JournalPort {
            override fun append(entry: JournalEntry) = true
            override fun readAll(): List<JournalEntry>? = emptyList()
            override fun clear() = Unit
        }
        override val log = object : Logger {
            override fun e(tag: String, msg: String) = Unit
            override fun w(tag: String, msg: String) = Unit
            override fun i(tag: String, msg: String) = Unit
            override fun d(tag: String, msg: String) = Unit
        }
    }

    private val all = Granted(36, setOf(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION,
        Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))

    private fun service(rec: RecorderPort?): ServiceController<MatchService> {
        WearPortsFactory.testOverride = rec?.let { r -> object : WearPortsFactory { override fun create(context: Context) = Ports(r) } }
        return Robolectric.buildService(MatchService::class.java).create()
    }

    @After fun clear() {
        WearPortsFactory.testOverride = null
        MatchService.testDataLayerPort = null
    }

    @Test
    fun startCommandIsStickyWithAndWithoutIntent() {
        val s = service(FakeRecorder(true)).get()
        assertEquals(Service.START_STICKY, s.onStartCommand(Intent(), 0, 1))
        assertEquals(Service.START_STICKY, s.onStartCommand(null, 0, 2))
    }

    @Test
    fun defaultPortsComeFromTheManifestFactoryAndRefuseToStart() {
        val s = service(null).get()
        assertNotNull(s.state.value)
        assertFalse(s.startMatch(all))
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertTrue(s.controller.startFailed())
        assertFalse(s.isForeground)
        assertTrue(shadowOf(s).isForegroundStopped)
    }

    @Test
    fun noPermittedServiceTypeMeansNoStartForeground() {
        val rec = FakeRecorder(true)
        val s = service(rec).get()
        for (sdk in listOf(35, 36)) {
            assertFalse(s.startMatch(Granted(sdk, setOf(Manifest.permission.POST_NOTIFICATIONS))))
            assertFalse(s.startMatch(Granted(sdk, emptySet())))
        }
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertNull(shadowOf(s).lastForegroundNotification)
    }

    @Test
    fun foregroundFromKickoffUntilSaveCompletes() {
        val rec = FakeRecorder(true)
        val s = service(rec).get()
        assertTrue(s.startMatch(all))
        assertEquals(MatchState.Id.PLAYING, s.controller.getState())
        assertTrue(s.isForeground)
        val sh = shadowOf(s)
        assertNotNull(sh.lastForegroundNotification)
        assertFalse(sh.isForegroundStopped)
        assertTrue(s.tickRunning) // a Match in progress ticks with no UI visible

        s.intent { it.onButton() }
        assertEquals(MatchState.Id.PAUSED, s.controller.getState())
        s.intent { it.onStopTapped() }
        assertEquals(MatchState.Id.SUMMARY, s.controller.getState())
        assertTrue(s.isForeground)
        s.intent { it.onSummaryDone() }
        assertEquals(MatchState.Id.SAVE_MENU, s.controller.getState())
        assertTrue(s.isForeground)
        s.intent { it.onSaveChosen() }
        assertEquals(1, rec.saves)
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertFalse(s.isForeground)
        assertTrue(sh.isForegroundStopped)
        assertFalse(s.tickRunning)
        assertTrue(sh.isStoppedBySelf)
    }

    /** Save writes the record to the outbox as `pending` before returning, as HsRecorder.save does. */
    private class OutboxRecorder(private val outbox: () -> Outbox) : RecorderPort {
        val id = UUID.nameUUIDFromBytes("save-sync".toByteArray()).toString()
        override fun create(spec: FieldSpec) = true
        override fun start() = Unit
        override fun stop() = Unit
        override fun addLap() = Unit
        override fun updateFacts(facts: MatchFacts) = Unit
        override fun save(): Boolean = outbox().write(id, """{"schema":1}""".toByteArray(), OutboxState.PENDING)
        override fun discard() = true
        override fun isRecording() = false
    }

    /** Kickoff, then Pause, Stop, Summary done and Save; returns the fake Data Layer puts seen at Save. */
    private fun saveWithUi(visible: Boolean): Pair<FakeDataLayer, OutboxRecorder> {
        val port = FakeDataLayer()
        MatchService.testDataLayerPort = port
        val ctx = RuntimeEnvironment.getApplication()
        val rec = OutboxRecorder { Outbox(File(ctx.filesDir, Outbox.DIR), SyncLog()) }
        val s = service(rec).get()
        s.setUiVisible(visible)
        assertTrue(s.startMatch(all))
        s.intent { it.onButton() }
        s.intent { it.onStopTapped() }
        s.intent { it.onSummaryDone() }
        assertTrue(port.puts.isEmpty()) // nothing in the outbox before Save
        s.intent { it.onSaveChosen() }
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        return port to rec
    }

    /** Requirements 9.2, 9.4: Save back to a visible PreMatch sends the saved record once. */
    @Test
    fun saveBackToVisiblePreMatchSendsThePendingRecord() {
        val (port, rec) = saveWithUi(visible = true)
        assertEquals(listOf(SyncContract.matchPath(rec.id)), port.puts.map { it.path })
    }

    @Test
    fun saveWithTheUiHiddenDoesNotSendFromThisPath() {
        val (port, _) = saveWithUi(visible = false)
        assertTrue(port.puts.isEmpty())
    }

    @Test
    fun tickRunsWhileTheUiIsVisibleAndPublishesEachSecond() {
        val s = service(FakeRecorder(true)).get()
        s.setUiVisible(true)
        assertTrue(s.tickRunning)
        val r0 = s.state.value!!.revision
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3))
        assertEquals(r0 + 3, s.state.value!!.revision)
        s.setUiVisible(false)
        assertFalse(s.tickRunning)
        assertTrue(shadowOf(s).isStoppedBySelf)
    }
}
