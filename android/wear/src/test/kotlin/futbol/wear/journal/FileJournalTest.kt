package futbol.wear.journal

import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.MatchState
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.wear.platform.MainThread
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Task 5.9: `FileJournal` over `journal.jsonl` (append + sync, torn tail, unreadable, clear). */
class FileJournalTest {
    @get:Rule val tmp = TemporaryFolder()

    class ListLog : Logger {
        val lines = ArrayList<String>()
        override fun e(tag: String, msg: String) { lines += "E $msg" }
        override fun w(tag: String, msg: String) { lines += "W $msg" }
        override fun i(tag: String, msg: String) { lines += "I $msg" }
        override fun d(tag: String, msg: String) = Unit
    }

    private val log = ListLog()
    private val e1 = JournalEntry(t = 10L, op = "button", epochMs = 1_765_500_000_000L, m = MetricsSnapshot(distanceM = 0.0))
    private val e2 = JournalEntry(t = 20L, op = "goal", args = JsonObject(mapOf("home" to JsonPrimitive(false))))

    @Before fun off() { MainThread.enabled = false }
    @After fun on() { MainThread.enabled = true }

    @Test
    fun noFileReadsEmptyAndAppendsReadBackInOrder() {
        val j = FileJournal(tmp.root, log)
        assertEquals(emptyList<JournalEntry>(), j.readAll())
        assertTrue(j.append(e1))
        assertTrue(j.append(e2))
        assertEquals(listOf(e1, e2), FileJournal(tmp.root, log).readAll()) // a new instance: the process restarted
        assertEquals(2, j.file.readText().count { it == '\n' })
    }

    @Test
    fun kickoffEntryRunsTheHookFirst() {
        var kicks = 0
        val j = FileJournal(tmp.root, log, onKickoff = { kicks++ })
        j.append(e1); j.append(e2)
        assertEquals(1, kicks)
    }

    @Test
    fun tornLastLineIsDroppedAndCutSoLaterAppendsStayReadable() {
        val j = FileJournal(tmp.root, log)
        j.append(e1)
        j.file.appendText(JournalCodec.encode(e2).take(9)) // the process died inside the write
        assertEquals(listOf(e1), j.readAll())
        assertTrue(log.lines.any { it.startsWith("W torn last line") })
        assertTrue(j.append(e2))
        assertEquals(listOf(e1, e2), j.readAll())
    }

    @Test
    fun aCorruptCompleteLineMakesTheJournalUnreadable() {
        val j = FileJournal(tmp.root, log)
        j.append(e1)
        j.file.appendText("{\"t\":oops}\n")
        j.append(e2)
        assertNull(j.readAll())
        assertTrue(log.lines.any { it.startsWith("E line 2 unreadable") })
    }

    @Test
    fun clearDeletesAndAppendFailureReturnsFalse() {
        val j = FileJournal(tmp.root, log)
        j.append(e1)
        j.clear()
        assertFalse(j.file.exists())
        assertEquals(emptyList<JournalEntry>(), j.readAll())
        val gone = FileJournal(java.io.File(tmp.root, "missing-dir"), log)
        assertFalse(gone.append(e1))
        assertTrue(log.lines.any { it.startsWith("E append failed") })
    }

    /** A live Core journals to the file; a fresh Core restores the same state from it. */
    @Test
    fun liveCoreJournalRestoresFromTheFile() {
        var now = 1_000_000L
        var dist = 0.0
        val time = object : TimeSource { override fun nowMs() = now; override fun epochMs() = now + 1_765_000_000_000L }
        val metrics = object : MetricsPort { override fun read() = MetricsSnapshot(elapsedTimeMs = now - 1_000_000L, distanceM = dist, hr = 140, speedMps = 3.0) }
        fun controller(j: JournalPort): MatchController {
            val values = mutableMapOf<String, Stored>()
            val store = object : KeyValueStore {
                override fun get(key: String) = values[key]
                override fun set(key: String, value: Stored): Boolean { values[key] = value; return true }
            }
            return MatchController(
                object : RecorderPort {
                    override fun create(spec: FieldSpec) = true
                    override fun start() = Unit
                    override fun stop() = Unit
                    override fun addLap() = Unit
                    override fun updateFacts(facts: MatchFacts) = Unit
                    override fun save() = true
                    override fun discard() = true
                    override fun isRecording() = true
                },
                metrics,
                object : GpsPort { override fun enable() = Unit; override fun disable() = Unit },
                object : AlertPort {
                    override fun endOfHalf() = Unit
                    override fun goalTick() = Unit
                    override fun shootoutDecided() = Unit
                    override fun sideline(on: Boolean) = Unit
                },
                time, SettingsModel(store).also { it.load() }, j, log,
            )
        }
        val live = controller(FileJournal(tmp.root, log))
        live.onButton()
        for (i in 1..70) { now += 1000; dist += 3.0; live.tick() }
        live.onGoal(true)
        live.onButton() // pause
        live.onEndHalfConfirmed()
        assertEquals(MatchState.Id.HALFTIME, live.getState())
        now += 5000
        live.onButton() // second half kickoff
        now += 3000; dist += 9.0; live.tick()
        live.onGoal(false)

        val entries = FileJournal(tmp.root, log).readAll()!!
        assertTrue(entries.any { it.op == "endHalfConfirmed" && it.stats != null && it.samples != null })
        val restored = controller(object : JournalPort {
            override fun append(entry: JournalEntry) = true
            override fun readAll() = entries
            override fun clear() = Unit
        })
        assertTrue(restored.restore(entries, now))
        assertEquals(MatchState.Id.PLAYING, restored.getState())
        assertEquals(live.getPeriod(), restored.getPeriod())
        assertEquals(live.homeScore(), restored.homeScore())
        assertEquals(live.awayScore(), restored.awayScore())
        assertEquals(live.clockMs(), restored.clockMs())
        assertEquals(live.periodStats().first(), restored.periodStats().first())
    }
}
