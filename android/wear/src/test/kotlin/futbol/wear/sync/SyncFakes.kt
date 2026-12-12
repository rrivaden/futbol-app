package futbol.wear.sync

import futbol.core.Logger
import futbol.core.TimeSource
import java.io.File
import java.util.UUID

/** Fake Data Layer: records every put and delete; a put completes now ([autoComplete]) or on [complete]. */
class FakeDataLayer(var autoComplete: Boolean = true, var putSucceeds: Boolean = true) : DataLayerPort {
    val puts = mutableListOf<MatchItem>()
    val deletes = mutableListOf<String>()
    private val waiting = mutableListOf<(Boolean) -> Unit>()

    override fun putMatch(item: MatchItem, done: (Boolean) -> Unit) {
        puts += item
        if (autoComplete) done(putSucceeds) else waiting += done
    }

    override fun deleteMatch(path: String) { deletes += path }

    fun complete(ok: Boolean) { waiting.toList().forEach { it(ok) }; waiting.clear() }
}

class FakeTime(var epoch: Long = 1_800_000_000_000L) : TimeSource {
    override fun nowMs(): Long = 0
    override fun epochMs(): Long = epoch
}

class SyncLog : Logger {
    val lines = mutableListOf<String>()
    override fun e(tag: String, msg: String) { lines += "E $tag: $msg" }
    override fun w(tag: String, msg: String) { lines += "W $tag: $msg" }
    override fun i(tag: String, msg: String) { lines += "I $tag: $msg" }
    override fun d(tag: String, msg: String) { lines += "D $tag: $msg" }
}

/** Outbox + fake Data Layer + sync + message handler over one temp dir. */
class SyncRig(root: File) {
    val log = SyncLog()
    val time = FakeTime()
    val port = FakeDataLayer()
    val outbox = Outbox(File(root, Outbox.DIR), log)
    val sync = DataLayerSync(outbox, port, time, log)
    val handler = OutboxMessageHandler(outbox, sync, log)

    fun id(n: Int): String = UUID.nameUUIDFromBytes("m$n".toByteArray()).toString()
    fun rec(n: Int): ByteArray = """{"schema":1,"m":$n}""".toByteArray()
    fun add(n: Int, state: OutboxState): String {
        val id = id(n)
        val base = if (state == OutboxState.HELD) OutboxState.HELD else OutboxState.PENDING
        check(outbox.write(id, rec(n), base))
        when (state) {
            OutboxState.SENT -> check(outbox.markSent(id))
            OutboxState.REJECTED -> check(outbox.markRejected(id))
            else -> Unit
        }
        return id
    }
}
