package futbol.wear.ongoing

import futbol.core.AlertPort
import futbol.core.FieldSpec
import futbol.core.GpsPort
import futbol.core.JournalPort
import futbol.core.KeyValueStore
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.MatchFacts
import futbol.core.MetricsPort
import futbol.core.MetricsSnapshot
import futbol.core.RecorderPort
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.TimeSource
import futbol.core.journal.JournalEntry

/** A real MatchController over inert ports and a hand-driven clock, for the 5.4 tests. */
class TestMatch(clockDown: Boolean, scoreOn: Boolean = true, halfLen: Int = 45) {
    var now = 1_000_000L
    private val time = object : TimeSource {
        override fun nowMs() = now
        override fun epochMs() = now
    }
    private val values = mutableMapOf<String, Stored>(
        SettingsModel.KEY_CLOCK_DOWN to Stored.Bool(clockDown),
        SettingsModel.KEY_SCORE_ON to Stored.Bool(scoreOn),
        SettingsModel.KEY_HALF_LEN to Stored.Int(halfLen),
    )
    private val store = object : KeyValueStore {
        override fun get(key: String): Stored? = values[key]
        override fun set(key: String, value: Stored): Boolean { values[key] = value; return true }
    }
    val settings = SettingsModel(store).also { it.load() }
    val c = MatchController(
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
        object : MetricsPort { override fun read() = MetricsSnapshot() },
        object : GpsPort { override fun enable() = Unit; override fun disable() = Unit },
        object : AlertPort {
            override fun endOfHalf() = Unit
            override fun goalTick() = Unit
            override fun shootoutDecided() = Unit
            override fun sideline(on: Boolean) = Unit
        },
        time,
        settings,
        object : JournalPort {
            override fun append(entry: JournalEntry) = true
            override fun readAll(): List<JournalEntry>? = emptyList()
            override fun clear() = Unit
        },
        object : Logger {
            override fun e(tag: String, msg: String) = Unit
            override fun w(tag: String, msg: String) = Unit
            override fun i(tag: String, msg: String) = Unit
            override fun d(tag: String, msg: String) = Unit
        },
    )

    fun advance(ms: Long) {
        now += ms
        c.tick()
    }
}
