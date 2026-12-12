package futbol.wear

import android.content.Context
import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry
import futbol.wear.platform.AndroidLogger
import futbol.wear.platform.AndroidTime
import futbol.wear.platform.MainThread

/**
 * Release port set. Task 5.1 stub: the platform adapters arrive in 5.2 (PrefsStore, Haptics,
 * RouteGate, HsMetrics), 5.3 (HsRecorder, which replaces this file's wiring) and 5.9 (journal).
 * Until then the recorder refuses [RecorderPort.create], so a Start shows "Can't start" and no
 * Match runs on stub ports.
 */
class DefaultWearPortsFactory : WearPortsFactory {
    override fun create(context: Context): WearPorts = object : WearPorts {
        override val recorder: RecorderPort = StubRecorder
        override val metrics: MetricsPort = StubMetrics
        override val gps: GpsPort = StubGps
        override val alerts: AlertPort = StubAlerts
        override val time: TimeSource = AndroidTime
        override val store: KeyValueStore = MemoryStore()
        override val journal: JournalPort = MemoryJournal()
        override val log: Logger = AndroidLogger
    }
}

internal object StubRecorder : RecorderPort {
    override fun create(spec: FieldSpec): Boolean { MainThread.check("RecorderPort.create"); return false }
    override fun start() = MainThread.check("RecorderPort.start")
    override fun stop() = MainThread.check("RecorderPort.stop")
    override fun addLap() = MainThread.check("RecorderPort.addLap")
    override fun updateFacts(facts: MatchFacts) = MainThread.check("RecorderPort.updateFacts")
    override fun save(): Boolean { MainThread.check("RecorderPort.save"); return true }
    override fun discard(): Boolean { MainThread.check("RecorderPort.discard"); return true }
    override fun isRecording(): Boolean = false
}

internal object StubMetrics : MetricsPort {
    override fun read(): MetricsSnapshot { MainThread.check("MetricsPort.read"); return MetricsSnapshot() }
}

internal object StubGps : GpsPort {
    override fun enable() = MainThread.check("GpsPort.enable")
    override fun disable() = MainThread.check("GpsPort.disable")
}

internal object StubAlerts : AlertPort {
    override fun endOfHalf() = MainThread.check("AlertPort.endOfHalf")
    override fun goalTick() = MainThread.check("AlertPort.goalTick")
    override fun shootoutDecided() = MainThread.check("AlertPort.shootoutDecided")
    override fun sideline(on: Boolean) = MainThread.check("AlertPort.sideline")
}

internal class MemoryStore : KeyValueStore {
    private val m = HashMap<String, Stored>()
    override fun get(key: String): Stored? { MainThread.check("KeyValueStore.get"); return m[key] }
    override fun set(key: String, value: Stored): Boolean { MainThread.check("KeyValueStore.set"); m[key] = value; return true }
}

internal class MemoryJournal : JournalPort {
    private val entries = ArrayList<JournalEntry>()
    override fun append(entry: JournalEntry): Boolean { MainThread.check("JournalPort.append"); entries += entry; return true }
    override fun readAll(): List<JournalEntry>? { MainThread.check("JournalPort.readAll"); return entries.toList() }
    override fun clear() { MainThread.check("JournalPort.clear"); entries.clear() }
}
