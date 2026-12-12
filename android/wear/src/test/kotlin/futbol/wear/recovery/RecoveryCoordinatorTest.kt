package futbol.wear.recovery

import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.MatchState
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.SettingsModel
import futbol.core.journal.JournalEntry
import futbol.wear.MemoryJournal
import futbol.wear.MemoryStore
import futbol.wear.health.ControllerRecordSource
import futbol.wear.health.FakeTime
import futbol.wear.health.RouteGate
import futbol.wear.health.Tracked
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * Task 5.9 (Requirements 4.4-4.7, plan §2 finding 2): the exercise query runs before restore();
 * without an owned exercise the route gate ends closed and the recorder sees only updateFacts;
 * a throwing or slow query counts as no exercise; the recovered Match is `held` under its id.
 */
@RunWith(RobolectricTestRunner::class)
class RecoveryCoordinatorTest {
    @get:Rule val tmp = TemporaryFolder()

    private val order = ArrayList<String>()
    private val logs = ArrayList<String>()
    private val log = object : Logger {
        override fun e(tag: String, msg: String) { logs += "E $msg" }
        override fun w(tag: String, msg: String) { logs += "W $msg" }
        override fun i(tag: String, msg: String) { logs += "I $msg" }
        override fun d(tag: String, msg: String) = Unit
    }
    private val time = FakeTime()
    private val journal = MemoryJournal()
    private val recorder = object : RecorderPort {
        override fun create(spec: FieldSpec): Boolean { order += "create"; return true }
        override fun start() { order += "start" }
        override fun stop() { order += "stop" }
        override fun addLap() { order += "lap" }
        override fun updateFacts(facts: MatchFacts) { order += "updateFacts" }
        override fun save(): Boolean { order += "save"; return true }
        override fun discard(): Boolean { order += "discard"; return true }
        override fun isRecording() = false
    }
    private val metrics = object : MetricsPort { override fun read() = MetricsSnapshot() }
    private val alerts = object : AlertPort {
        override fun endOfHalf() = Unit
        override fun goalTick() = Unit
        override fun shootoutDecided() = Unit
        override fun sideline(on: Boolean) = Unit
    }
    private var owned = false
    private val gate = RouteGate(prepare = { _, _ -> }, owned = { owned }, sink = {}, log = log)
    private val outbox by lazy { Outbox(tmp.newFolder("outbox"), log) }

    private fun controller() = MatchController(recorder, metrics, gate, alerts, time, SettingsModel(MemoryStore()).also { it.load() }, journal, log)

    /** A live Match journaled to [journal]: kickoff, a goal, 3 minutes played. */
    private fun liveJournal(): List<JournalEntry> {
        val live = controller()
        live.onButton()
        time.advance(60_000)
        live.onGoal(true)
        time.advance(120_000)
        live.tick()
        return journal.readAll()!!
    }

    private fun exercise(tracked: suspend () -> Tracked) = object : ExerciseRecovery {
        val calls = ArrayList<String>()
        override suspend fun tracked(): Tracked { order += "query"; return tracked() }
        override fun adopt() { order += "adopt"; owned = true; calls += "adopt" }
        override fun endOrphan() { calls += "end" }
    }

    private fun coordinator(c: MatchController, ex: ExerciseRecovery?, timeoutMs: Long = 5_000) =
        RecoveryCoordinator(journal, c, ex, outbox, ControllerRecordSource(c, "test")::record, time, log, timeoutMs)

    @Test
    fun queryRunsBeforeRestoreAndNoExerciseLeavesTheGateClosedAndAHeldRecord() = runBlocking {
        val entries = liveJournal()
        order.clear()
        val c = controller()
        val ex = exercise { Tracked.NONE }
        assertEquals(RecoveryCoordinator.Outcome.ENDED, coordinator(c, ex).recover())
        assertEquals("query", order.first())
        assertTrue(order.indexOf("query") < order.indexOf("updateFacts"))
        // Cache-only reconciliation: no create/start/stop, the gate stays closed.
        assertTrue(order.toString(), order.all { it == "query" || it == "updateFacts" })
        assertFalse(gate.open)
        assertEquals(MatchState.Id.SUMMARY, c.getState())
        assertEquals(MatchState.EndReason.STOPPED, c.endReason())
        assertTrue(journal.readAll()!!.isEmpty())
        val id = MatchIds.fromKickoff(entries[0].epochMs!!)
        assertEquals(listOf(id to OutboxState.HELD), outbox.list())
        assertEquals(0, outbox.unsyncedCount())
    }

    @Test
    fun killBetweenTheHeldWriteAndTheJournalClearRecoversTheSameMatchOnce() = runBlocking {
        val entries = liveJournal()
        val id = MatchIds.fromKickoff(entries[0].epochMs!!)
        // First recovery: the held copy is written before the clear; the process dies at clear().
        var heldAtClear: List<Pair<String, OutboxState>>? = null
        val killed = object : futbol.core.JournalPort by journal {
            override fun clear() { heldAtClear = outbox.list() }
        }
        val c1 = controller()
        val first = RecoveryCoordinator(killed, c1, null, outbox, ControllerRecordSource(c1, "test")::record, time, log)
        assertEquals(RecoveryCoordinator.Outcome.ENDED, first.recover())
        assertEquals(listOf(id to OutboxState.HELD), heldAtClear)
        assertEquals(entries, journal.readAll())
        val bytes = outbox.read(id)!!
        // Next start: same journal, same id, the held write is idempotent, then the journal is cleared.
        val c2 = controller()
        assertEquals(RecoveryCoordinator.Outcome.ENDED, coordinator(c2, null).recover())
        assertEquals(listOf(id to OutboxState.HELD), outbox.list())
        assertTrue(bytes.contentEquals(outbox.read(id)!!))
        assertTrue(journal.readAll()!!.isEmpty())
    }

    @Test
    fun ownedExerciseIsAdoptedBeforeTheReplayWithoutCreateOrStart() = runBlocking {
        liveJournal()
        order.clear()
        val c = controller()
        val co = coordinator(c, exercise { Tracked.OWNED })
        assertEquals(RecoveryCoordinator.Outcome.OWNED, co.recover())
        assertEquals(listOf("query", "adopt"), order.take(2))
        assertFalse(order.contains("create") || order.contains("start"))
        assertTrue(gate.open) // owned: the replay's gps.enable() opens the route gate
        assertEquals(MatchState.Id.PLAYING, c.getState())
        assertTrue(outbox.list().isEmpty())
        assertEquals(1, co.recovered.count)
    }

    @Test
    fun throwingOrSlowQueryCountsAsNoExercise() = runBlocking {
        liveJournal()
        val c1 = controller()
        assertEquals(RecoveryCoordinator.Outcome.ENDED, coordinator(c1, exercise { throw IllegalStateException("x") }).recover())
        assertTrue(logs.contains("W exercise query failed (IllegalStateException), treated as no exercise"))
        assertFalse(gate.open)
        journal.clear()
        outbox.list().forEach { outbox.deleteHeld(it.first) }
        liveJournal()
        val c2 = controller()
        assertEquals(RecoveryCoordinator.Outcome.ENDED, coordinator(c2, exercise { delay(10_000); Tracked.OWNED }, timeoutMs = 50).recover())
        assertTrue(logs.contains("W exercise query timed out, treated as no exercise"))
        assertEquals(MatchState.Id.SUMMARY, c2.getState())
    }

    @Test
    fun badJournalIsDiscardedAndEmptyIsNothing() = runBlocking {
        val c = controller()
        assertEquals(RecoveryCoordinator.Outcome.NOTHING, coordinator(c, null).recover())
        journal.append(JournalEntry(t = 5, op = "goal"))
        assertEquals(RecoveryCoordinator.Outcome.DISCARDED, coordinator(c, null).recover())
        assertTrue(logs.contains("E journal does not start with the kickoff, discarded"))
        assertTrue(journal.readAll()!!.isEmpty())
        assertEquals(MatchState.Id.PRE_MATCH, c.getState())
    }

    @Test
    fun orphanHeldIsPromotedAndOrphanExerciseEndedOnlyWhileIdle() = runBlocking {
        val id = MatchIds.fromKickoff(42L)
        assertTrue(outbox.write(id, "{}".toByteArray(), OutboxState.HELD))
        val ex = exercise { Tracked.OWNED }
        val c = controller()
        coordinator(c, ex).cleanOrphans { true }
        assertEquals(OutboxState.PENDING, outbox.state(id))
        assertEquals(listOf("end"), ex.calls)
        val ex2 = exercise { Tracked.OWNED }
        coordinator(c, ex2).cleanOrphans { false } // a Match started while the query ran
        assertTrue(ex2.calls.isEmpty())
    }
}
