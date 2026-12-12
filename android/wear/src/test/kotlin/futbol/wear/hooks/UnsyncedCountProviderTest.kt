package futbol.wear.hooks

import android.content.Context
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
import futbol.core.present.PreMatchModel
import futbol.wear.sync.Outbox
import futbol.wear.sync.OutboxState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.io.File
import java.util.UUID

/**
 * Requirement 9.4: the PreMatch count is `pending` + `sent`; 0 hides the row, 1 and 3 format
 * through `PreMatchModel` ("UnsyncedFormat"); `rejected` and `held` are excluded.
 */
@RunWith(RobolectricTestRunner::class)
class UnsyncedCountProviderTest {
    private val log = object : Logger {
        override fun e(tag: String, msg: String) = Unit
        override fun w(tag: String, msg: String) = Unit
        override fun i(tag: String, msg: String) = Unit
        override fun d(tag: String, msg: String) = Unit
    }
    private val store = object : KeyValueStore {
        override fun get(key: String): Stored? = null
        override fun set(key: String, value: Stored) = true
    }
    private val settings = SettingsModel(store)
    private val controller = MatchController(
        object : RecorderPort {
            override fun create(spec: FieldSpec) = true
            override fun start() = Unit
            override fun stop() = Unit
            override fun addLap() = Unit
            override fun updateFacts(facts: MatchFacts) = Unit
            override fun save() = true
            override fun discard() = true
            override fun isRecording() = false
        },
        object : MetricsPort { override fun read() = MetricsSnapshot() },
        object : GpsPort { override fun enable() = Unit; override fun disable() = Unit },
        object : AlertPort {
            override fun endOfHalf() = Unit
            override fun goalTick() = Unit
            override fun shootoutDecided() = Unit
            override fun sideline(on: Boolean) = Unit
        },
        object : TimeSource {
            override fun nowMs() = 0L
            override fun epochMs() = 0L
        },
        settings,
        object : JournalPort {
            override fun append(entry: JournalEntry) = true
            override fun readAll(): List<JournalEntry>? = emptyList()
            override fun clear() = Unit
        },
        log,
    )
    private val context: Context = RuntimeEnvironment.getApplication()
    private val outbox = Outbox(File(context.filesDir, Outbox.DIR), log)
    private fun id(n: Int) = UUID.nameUUIDFromBytes("m$n".toByteArray()).toString()
    private fun model(p: UnsyncedCountProvider) = PreMatchModel.build(controller, settings, p.count())

    @Test
    fun emptyOutboxHidesTheRow() {
        val m = model(UnsyncedCountProvider(context))
        assertEquals(0, m.unsyncedCount)
        assertNull(m.unsyncedText)
    }

    @Test
    fun countsPendingAndSentOnlyAndFormats() {
        val p = UnsyncedCountProvider(context)
        outbox.write(id(1), "{}".toByteArray(), OutboxState.HELD)
        outbox.write(id(2), "{}".toByteArray(), OutboxState.PENDING)
        outbox.markRejected(id(2))
        assertNull(model(p).unsyncedText)
        outbox.write(id(3), "{}".toByteArray(), OutboxState.PENDING)
        assertEquals("1 not synced", model(p).unsyncedText)
        outbox.write(id(4), "{}".toByteArray(), OutboxState.PENDING)
        outbox.markSent(id(4))
        outbox.write(id(5), "{}".toByteArray(), OutboxState.PENDING)
        assertEquals(3, p.count())
        assertEquals("3 not synced", model(p).unsyncedText)
        // Save promotes the held record; an ack removes one.
        outbox.promote(id(1))
        assertEquals(4, p.count())
        outbox.ack(id(4))
        assertEquals(3, model(p).unsyncedCount)
    }
}
