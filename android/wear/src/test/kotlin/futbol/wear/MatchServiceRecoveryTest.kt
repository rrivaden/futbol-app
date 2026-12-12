package futbol.wear

import android.Manifest
import android.app.ForegroundServiceStartNotAllowedException
import android.app.MissingForegroundServiceTypeException
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import androidx.health.services.client.data.DataType
import futbol.core.AlertPort
import futbol.core.Logger
import futbol.core.MatchState
import futbol.core.present.MenuModel
import futbol.core.present.OverlayEvents
import futbol.wear.health.FakeGateway
import futbol.wear.health.FakeTime
import futbol.wear.health.Tracked
import futbol.wear.journal.FileJournal
import futbol.wear.journal.SampleLog
import futbol.wear.perm.READ_HEART_RATE
import futbol.wear.platform.PrefsStore
import futbol.wear.recovery.MatchIds
import futbol.wear.recovery.RecoveryNotice
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import futbol.wear.ui.WearView
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import java.io.File

/**
 * Task 5.9 part 2 (Requirements 4.4-4.7, 4.10; phase 5 plan §2 and §6 incl. finding 11):
 * MatchService over DefaultWearPorts and a fake ExerciseGateway, one "process" per service
 * instance (same files, new ports and gateway).
 */
@RunWith(RobolectricTestRunner::class)
class MatchServiceRecoveryTest {
    private class ListLog : Logger {
        val lines = ArrayList<String>()
        override fun e(tag: String, msg: String) { lines += "E $msg" }
        override fun w(tag: String, msg: String) { lines += "W $msg" }
        override fun i(tag: String, msg: String) { lines += "I $msg" }
        override fun d(tag: String, msg: String) = Unit
    }
    private val app: android.app.Application get() = RuntimeEnvironment.getApplication()
    private val log = ListLog()
    private val time = FakeTime()
    private var gateway = FakeGateway()
    private val prepared = ArrayList<Pair<Boolean, Boolean>>()
    private val alerts = object : AlertPort {
        override fun endOfHalf() = Unit
        override fun goalTick() = Unit
        override fun shootoutDecided() = Unit
        override fun sideline(on: Boolean) = Unit
    }
    private val outbox get() = Outbox(File(app.filesDir, Outbox.DIR), log)
    private val journalFile get() = File(app.filesDir, FileJournal.FILE_NAME)
    private val health = ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH
    private val location = ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION

    @Before
    fun setUp() {
        File(app.filesDir, Outbox.DIR).deleteRecursively()
        journalFile.delete()
        File(app.filesDir, SampleLog.FILE_NAME).delete()
        app.getSharedPreferences(PrefsStore.NAME, Context.MODE_PRIVATE).edit().clear().commit()
        GateCache.shared.supported = setOf(DataType.HEART_RATE_BPM, DataType.DISTANCE_TOTAL, DataType.CALORIES_TOTAL, DataType.LOCATION)
        grant(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION, Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.POST_NOTIFICATIONS)
        GateCache.shared.granted = futbol.wear.perm.Granted.of(app)
        WearPortsFactory.testOverride = object : WearPortsFactory {
            override fun create(context: Context): WearPorts = DefaultWearPorts(
                context, gateway, alerts, PrefsStore.of(context, log),
                prepare = { g, h -> prepared += g to h }, time = time, log = log,
            )
        }
    }

    @After
    fun tearDown() {
        WearPortsFactory.testOverride = null
        GateCache.shared.supported = null
        GateCache.shared.granted = null
    }

    private fun grant(vararg p: String) = shadowOf(app).grantPermissions(*p)
    private fun deny(vararg p: String) = shadowOf(app).denyPermissions(*p)

    private fun service(): MatchService = Robolectric.buildService(MatchService::class.java).create().get()

    /** A live Match in the first process: kickoff and two minutes played; returns the kickoff epoch. */
    private var live: MatchService? = null
    private fun liveMatch(): Long {
        val s = service().also { live = it }
        assertTrue(s.startMatch(futbol.wear.perm.Granted.of(app)))
        val kickoff = s.controller.kickoffEpochMs()!!
        time.advance(120_000)
        s.intent { it.tick() }
        return kickoff
    }

    /** The second process: a new gateway reporting [tracked], a new service recording its startForeground calls. */
    private fun restarted(tracked: Tracked, fgError: Exception? = null): Pair<MatchService, ArrayList<Int>> {
        gateway = FakeGateway().also { g -> g.tracked = { tracked } }
        val s = service()
        val types = ArrayList<Int>()
        s.startForegroundOverride = { t -> types += t; fgError?.let { throw it } }
        return s to types
    }

    private fun recoveredToasts(s: MatchService, after: Long): Int =
        (s.state.value!!.view as WearView).events.count { it.seq > after && it.event == OverlayEvents.Toast("MatchRecovered", OverlayEvents.ToastKind.INFO) }

    private fun notification() = shadowOf(app.getSystemService(NotificationManager::class.java)).getNotification(RecoveryNotice.NOTIFICATION_ID)

    @Test
    fun restartWithAnOwnedExerciseGoesForegroundWithHealthOnlyAndResumesWithoutCreateOrStart() {
        liveMatch()
        val (s, types) = restarted(Tracked.OWNED)
        s.onStartCommand(null, 0, 1)
        assertEquals(listOf(health), types) // once, health type, no location
        assertTrue(s.isForeground)
        assertEquals(listOf("attach"), gateway.calls) // callback rebound, no start/resume
        assertEquals(MatchState.Id.PLAYING, s.controller.getState())
        assertTrue(s.tickRunning)
        // The activity starts afterwards: the foreground state is upgraded to the full set.
        s.onStartCommand(Intent(app, MatchService::class.java), 0, 2)
        assertEquals(listOf(health, health or location), types)
    }

    @Test
    fun restartWithoutExerciseEndsStoppedAndWritesHeldThenSavePromotesIt() {
        val kickoff = liveMatch()
        val (s, _) = restarted(Tracked.NONE)
        s.onStartCommand(null, 0, 1)
        assertEquals(MatchState.Id.SUMMARY, s.controller.getState())
        assertEquals(MatchState.EndReason.STOPPED, s.controller.endReason())
        assertFalse(gateway.calls.contains("start") || gateway.calls.contains("attach"))
        val id = MatchIds.fromKickoff(kickoff)
        assertEquals(listOf(id to OutboxState.HELD), outbox.list())
        assertEquals(0, outbox.unsyncedCount()) // held: not sent, not counted
        assertTrue(outbox.toSend().isEmpty())
        assertTrue(FileJournal(app.filesDir, log).readAll()!!.isEmpty())
        s.intent { it.onSummaryDone() }
        s.intent { assertTrue(it.onSaveChosen()) }
        assertEquals(listOf(id to OutboxState.PENDING), outbox.list())
        assertFalse(gateway.calls.contains("end")) // no exercise to end
    }

    @Test
    fun discardOfARecoveredMatchDeletesTheHeldRecord() {
        liveMatch()
        val (s, _) = restarted(Tracked.NONE)
        s.onStartCommand(null, 0, 1)
        assertEquals(1, outbox.held().size)
        s.intent { it.onSummaryDone() }
        s.intent { assertTrue(it.onDiscardConfirmed()) }
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
        assertTrue(outbox.list().isEmpty())
    }

    @Test
    fun recorderLostJournalRecoversLostWithSaveAndDiscardButNoResume() {
        liveMatch()
        gateway.platformEnds(4) // the platform ended our exercise mid-Match → onRecorderLost (posted)
        shadowOf(android.os.Looper.getMainLooper()).idle()
        val (s, _) = restarted(Tracked.NONE)
        s.onStartCommand(null, 0, 1)
        assertEquals(MatchState.EndReason.LOST, s.controller.endReason())
        s.intent { it.onSummaryDone() }
        val menu = MenuModel.saveMenu(s.controller)
        assertTrue(menu.items.first { it.id == MenuModel.Id.SAVE }.enabled)
        assertTrue(menu.items.first { it.id == MenuModel.Id.DISCARD }.enabled)
        assertFalse(menu.items.first { it.id == MenuModel.Id.RESUME }.enabled)
        assertEquals(1, outbox.held().size) // the live held copy, overwritten by recovery under the same id
    }

    @Test
    fun startForegroundExceptionsTakeTheNotificationPathAndKeepTheJournal() {
        val errors = listOf<Exception>(
            SecurityException("no"),
            ForegroundServiceStartNotAllowedException("bg"),
            MissingForegroundServiceTypeException("type"),
        )
        for (err in errors) {
            journalFile.delete()
            liveMatch()
            val before = journalFile.readText()
            app.getSystemService(NotificationManager::class.java).cancelAll()
            val (s, types) = restarted(Tracked.OWNED, err)
            s.onStartCommand(null, 0, 1)
            assertEquals(err.javaClass.simpleName, 1, types.size)
            assertNotNull(err.javaClass.simpleName, notification())
            assertTrue(shadowOf(s).isStoppedBySelf)
            assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
            assertEquals(before, journalFile.readText())
            assertFalse(gateway.calls.contains("attach"))
        }
    }

    @Test
    fun fineLocationOnlyPostsTheNotificationWithoutStartForeground() {
        liveMatch()
        deny(READ_HEART_RATE, Manifest.permission.ACTIVITY_RECOGNITION)
        val (s, types) = restarted(Tracked.OWNED)
        s.onStartCommand(null, 0, 1)
        assertTrue(types.isEmpty())
        assertNotNull(notification())
        assertTrue(shadowOf(s).isStoppedBySelf)
        assertTrue(FileJournal(app.filesDir, log).readAll()!!.isNotEmpty())
    }

    @Test
    fun postNotificationsDeniedPostsNothingAndWaitsForAppStart() {
        liveMatch()
        deny(Manifest.permission.POST_NOTIFICATIONS)
        val (s, _) = restarted(Tracked.OWNED, SecurityException("no"))
        s.onStartCommand(null, 0, 1)
        assertNull(notification())
        assertTrue(log.lines.contains("W recovery waits for app start"))
        assertTrue(shadowOf(s).isStoppedBySelf)
        assertTrue(FileJournal(app.filesDir, log).readAll()!!.isNotEmpty())
        // The app starts later: recovery runs with the full type set.
        grant(Manifest.permission.POST_NOTIFICATIONS)
        val (a, types) = restarted(Tracked.OWNED)
        a.setUiVisible(true)
        val seq = (a.state.value!!.view as WearView).events.maxOfOrNull { it.seq } ?: 0L
        a.onStartCommand(Intent(app, MatchService::class.java), 0, 1)
        assertEquals(listOf(health or location), types)
        assertEquals(MatchState.Id.PLAYING, a.controller.getState())
        assertEquals(1, recoveredToasts(a, seq))
        a.publish()
        assertEquals(1, recoveredToasts(a, seq)) // one-shot
    }

    @Test
    fun recoveredToastWaitsForTheUiAndShowsOnce() {
        liveMatch()
        val (s, _) = restarted(Tracked.OWNED)
        val seq = (s.state.value!!.view as WearView).events.maxOfOrNull { it.seq } ?: 0L
        s.onStartCommand(null, 0, 1)
        assertEquals(0, recoveredToasts(s, seq)) // no UI: held back
        s.setUiVisible(true)
        assertEquals(1, recoveredToasts(s, seq))
        s.publish()
        s.intent { it.tick() }
        assertEquals(1, recoveredToasts(s, seq))
    }

    @Test
    fun crashBetweenTheSaveOutboxWriteAndTheJournalClearLeavesOneRecord() {
        val kickoff = liveMatch()
        val live = live!!
        live.intent { it.onEndHalfConfirmed() }
        live.intent { it.onButton() }
        time.advance(60_000)
        live.intent { it.onEndHalfConfirmed() }
        live.intent { it.onFullTimeEndMatch() }
        live.intent { it.onEndMatchConfirmed() }
        if (live.controller.getState() == MatchState.Id.FULL_TIME) live.intent { it.onFullTimeEndMatch() }
        assertEquals(MatchState.Id.SUMMARY, live.controller.getState())
        live.intent { it.onSummaryDone() }
        val journalBefore = journalFile.readBytes()
        live.intent { assertTrue(it.onSaveChosen()) }
        val id = MatchIds.fromKickoff(kickoff)
        assertEquals(listOf(id to OutboxState.PENDING), outbox.list())
        journalFile.writeBytes(journalBefore) // the kill came before jrn.clear()
        val (r, _) = restarted(Tracked.NONE)
        r.onStartCommand(null, 0, 1)
        assertTrue(r.controller.getState() == MatchState.Id.SAVE_MENU || r.controller.getState() == MatchState.Id.SUMMARY)
        assertEquals(listOf(id to OutboxState.PENDING), outbox.list()) // held never demotes pending
        if (r.controller.getState() == MatchState.Id.SUMMARY) r.intent { it.onSummaryDone() }
        r.intent { assertTrue(it.onSaveChosen()) }
        assertEquals(listOf(id to OutboxState.PENDING), outbox.list())
    }

    @Test
    fun orphanHeldIsPromotedAtServiceStart() {
        val id = MatchIds.fromKickoff(7L)
        assertTrue(outbox.write(id, "{}".toByteArray(), OutboxState.HELD))
        val (s, types) = restarted(Tracked.NONE)
        s.onStartCommand(null, 0, 1)
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertTrue(types.isEmpty())
        assertTrue(shadowOf(s).isStoppedBySelf)
    }

    @Test
    fun orphanExerciseIsEndedAtServiceStart() {
        val (s, _) = restarted(Tracked.OWNED)
        s.onStartCommand(Intent(app, MatchService::class.java), 0, 1)
        assertEquals(listOf("end"), gateway.calls)
        assertTrue(log.lines.contains("W orphan exercise ended"))
        assertEquals(MatchState.Id.PRE_MATCH, s.controller.getState())
    }

    @Test
    fun preMatchShownWarmsUpGpsAndHr() {
        val s = service()
        s.setUiVisible(true)
        assertEquals(listOf(true to true), prepared)
    }
}
