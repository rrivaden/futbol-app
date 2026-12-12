package futbol.wear

import android.app.Service
import android.content.Context
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.wear.journal.FileJournal
import futbol.wear.journal.SampleLog
import futbol.wear.platform.AndroidTime
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import java.io.File

/**
 * Task 5.9 part 1 (Requirements 4.4, 4.5): START_STICKY before kickoff; a null-intent restart
 * logs I "restarted by system" and, with no journal, stops; an unreadable journal is discarded;
 * a journal on disk is kept. Default ports journal to `journal.jsonl` in filesDir.
 */
@RunWith(RobolectricTestRunner::class)
class MatchServiceRestartTest {
    private class ListLog : Logger {
        val lines = ArrayList<String>()
        override fun e(tag: String, msg: String) { lines += "E $msg" }
        override fun w(tag: String, msg: String) { lines += "W $msg" }
        override fun i(tag: String, msg: String) { lines += "I $msg" }
        override fun d(tag: String, msg: String) = Unit
    }

    private val log = ListLog()
    private val dir: File get() = RuntimeEnvironment.getApplication().filesDir

    private inner class Ports : WearPorts {
        override val recorder = object : RecorderPort {
            override fun create(spec: FieldSpec) = true
            override fun start() = Unit
            override fun stop() = Unit
            override fun addLap() = Unit
            override fun updateFacts(facts: MatchFacts) = Unit
            override fun save() = true
            override fun discard() = true
            override fun isRecording() = false
        }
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
        override val samples = SampleLog(dir, this@MatchServiceRestartTest.log) { 0L }
        override val journal = FileJournal(dir, this@MatchServiceRestartTest.log, onKickoff = { samples.clear() })
        override val log: Logger = this@MatchServiceRestartTest.log
    }

    private fun service(): MatchService {
        WearPortsFactory.testOverride = object : WearPortsFactory { override fun create(context: Context) = Ports() }
        return Robolectric.buildService(MatchService::class.java).create().get()
    }

    @After fun clear() { WearPortsFactory.testOverride = null }

    @Test
    fun stickyBeforeKickoffWithTheFileJournal() {
        val s = service()
        assertEquals(Service.START_STICKY, s.onStartCommand(android.content.Intent(), 0, 1))
    }

    @Test
    fun nullIntentWithoutJournalLogsAndStops() {
        val s = service()
        assertEquals(Service.START_STICKY, s.onStartCommand(null, 0, 1))
        assertTrue(log.lines.contains("I restarted by system"))
        assertTrue(log.lines.any { it.startsWith("I restarted by system, no journal") })
        assertTrue(shadowOf(s).isStoppedBySelf)
    }

    @Test
    fun nullIntentWithUnreadableJournalDiscardsItAndStops() {
        File(dir, FileJournal.FILE_NAME).writeText("not json\n")
        val s = service()
        s.onStartCommand(null, 0, 1)
        assertTrue(log.lines.contains("E journal unreadable, discarded"))
        assertFalse(File(dir, FileJournal.FILE_NAME).exists())
        assertTrue(shadowOf(s).isStoppedBySelf)
    }

    @Test
    fun kickoffJournalsToTheFileAndANullIntentRestartKeepsIt() {
        val first = service()
        first.intent { it.onButton() } // kickoff on the inert recorder (no foreground needed here)
        val lines = File(dir, FileJournal.FILE_NAME).readLines()
        assertEquals(1, lines.size)
        assertTrue(lines[0], lines[0].contains("\"do\":\"button\"") && lines[0].contains("\"epochMs\""))
        val entries = FileJournal(dir, log).readAll()!!
        assertEquals(listOf("button"), entries.map(JournalEntry::op))

        val restarted = service() // process death: new service, same files
        restarted.onStartCommand(null, 0, 1)
        // No permissions granted here: no foreground type, no notification permission → journal kept (task 5.9 part 2).
        assertTrue(log.lines.contains("W recovery waits for app start"))
        assertTrue(File(dir, FileJournal.FILE_NAME).exists())
    }
}
