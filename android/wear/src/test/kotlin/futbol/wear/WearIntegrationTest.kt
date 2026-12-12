package futbol.wear

import android.Manifest
import android.content.ComponentName
import android.content.Context
import androidx.health.services.client.data.DataType
import futbol.core.AlertPort
import futbol.core.MatchState
import futbol.core.record.MatchRecordValidator
import futbol.wear.health.FakeGateway
import futbol.wear.health.FakeTime
import futbol.wear.health.HsUpdate
import futbol.wear.perm.Granted
import futbol.wear.perm.READ_HEART_RATE
import futbol.wear.platform.AndroidLogger
import futbol.wear.platform.PrefsStore
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.io.File

/**
 * Phase 5 wiring: MatchService + DefaultWearPorts (HsRecorder, HsMetrics, RouteGate, SampleLog,
 * Outbox) over a fake ExerciseGateway, end to end; and the Settings path through MainActivity.
 */
@RunWith(RobolectricTestRunner::class)
class WearIntegrationTest {
    private val app: Context get() = RuntimeEnvironment.getApplication()
    private val all = Granted(
        36,
        setOf(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION, Manifest.permission.ACCESS_FINE_LOCATION),
    )
    private val gateway = FakeGateway()
    private val time = FakeTime()
    private lateinit var ports: DefaultWearPorts
    private val goals = ArrayList<String>()

    private val alerts = object : AlertPort {
        override fun endOfHalf() { goals += "half" }
        override fun goalTick() { goals += "goal" }
        override fun shootoutDecided() = Unit
        override fun sideline(on: Boolean) = Unit
    }

    @Before
    fun setUp() {
        File(app.filesDir, Outbox.DIR).deleteRecursively()
        app.getSharedPreferences(PrefsStore.NAME, Context.MODE_PRIVATE).edit().clear().commit()
        GateCache.shared.supported = setOf(
            DataType.HEART_RATE_BPM, DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL, DataType.LOCATION,
        )
        GateCache.shared.granted = all
        WearPortsFactory.testOverride = object : WearPortsFactory {
            override fun create(context: Context): WearPorts =
                DefaultWearPorts(context, gateway, alerts, PrefsStore.of(context, AndroidLogger), time = time)
                    .also { ports = it }
        }
    }

    @After
    fun tearDown() {
        WearPortsFactory.testOverride = null
        GateCache.shared.supported = null
        GateCache.shared.granted = null
    }

    @Test
    fun matchFromKickoffToSaveLeavesOnePendingValidRecord() {
        val s = Robolectric.buildService(MatchService::class.java).create().get()
        assertTrue(s.startMatch(all))
        assertEquals(MatchState.Id.PLAYING, s.controller.getState())
        assertEquals(listOf("start"), gateway.calls)

        // Metrics arrive through the port set and reach the Core's snapshot and the sample log.
        time.advance(60_000)
        (ports as DefaultWearPorts).onUpdate(
            HsUpdate(hrSamples = listOf(150.0), distanceTotalM = 500.0, caloriesTotal = 30.0),
        )
        s.intent { it.tick() }
        val snap = s.controller.snapshot()
        assertEquals(150, snap.hr)
        assertEquals(500.0, snap.distanceM!!, 0.01)
        assertEquals(1, ports.samples!!.hr().size)

        s.intent { it.onGoal(true) }
        assertEquals(listOf("goal"), goals)

        time.advance(60_000)
        s.intent { it.onEndHalfConfirmed() }
        assertEquals(MatchState.Id.HALFTIME, s.controller.getState())
        time.advance(60_000)
        s.intent { it.onButton() }
        assertEquals(MatchState.Id.PLAYING, s.controller.getState())
        time.advance(60_000)
        s.intent { it.onEndHalfConfirmed() }
        s.intent { it.onFullTimeEndMatch() }
        s.intent { it.onEndMatchConfirmed() }
        if (s.controller.getState() == MatchState.Id.FULL_TIME) s.intent { it.onFullTimeEndMatch() }
        assertEquals(MatchState.Id.SUMMARY, s.controller.getState())
        s.intent { it.onSummaryDone() }
        assertEquals(MatchState.Id.SAVE_MENU, s.controller.getState())
        s.intent { it.onSaveChosen() }
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertTrue(gateway.calls.contains("end"))

        val outbox = Outbox(File(app.filesDir, Outbox.DIR), AndroidLogger)
        val list = outbox.list()
        assertEquals(1, list.size)
        assertEquals(OutboxState.PENDING, list[0].second)
        val bytes = assertNotNull_(outbox.read(list[0].first))
        val r = MatchRecordValidator.validateBytes(bytes)
        assertTrue("record invalid: $r", r is MatchRecordValidator.Result.Valid)
    }

    @Test
    fun settingsChangeThroughMainActivityAccessIsPersisted() {
        val svc = Robolectric.buildService(MatchService::class.java).create().get()
        // onCreate needs the ambient library's platform classes, absent on the JVM: build the
        // activity without creating it and deliver the binding the way bindService would.
        val activity = Robolectric.buildActivity(MainActivity::class.java).get()
        val f = MainActivity::class.java.getDeclaredField("connection").apply { isAccessible = true }
        (f.get(activity) as android.content.ServiceConnection).onServiceConnected(ComponentName(app, MatchService::class.java), svc.LocalBinder())
        val model = assertNotNull_(activity.settings)
        assertTrue(model === svc.settings)
        svc.intent { assertTrue(it.applyHalfLength(25)) }
        assertEquals(25, model.halfLength())
        assertEquals(25, app.getSharedPreferences(PrefsStore.NAME, Context.MODE_PRIVATE).all.values.filterIsInstance<Int>().firstOrNull { it == 25 })
    }

    private fun <T : Any> assertNotNull_(v: T?): T { assertNotNull(v); return v!! }
}
