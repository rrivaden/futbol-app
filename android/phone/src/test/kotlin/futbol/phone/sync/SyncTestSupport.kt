package futbol.phone.sync

import futbol.phone.store.MemoryStoreIo
import java.io.IOException

/** Shared fakes for the task 6.2 tests. [events] records the order of store writes, sends, deletes and enqueues. */
class SyncRig {
    val events = ArrayList<String>()
    val io = RecordingStoreIo(events)
    val sent = ArrayList<Triple<String, String, ByteArray>>()
    val deleted = ArrayList<String>()
    val enqueued = ArrayList<String>()
    val messages = MessagePort { node, path, bytes -> sent += Triple(node, path, bytes); events += "send $path"; true }
    val data = DataPort { uri -> deleted += uri; events += "delete"; true }
    val queue = futbol.phone.health.HealthWriteQueue { id -> enqueued += id; events += "enqueue" }
}

/** [MemoryStoreIo] that appends "write <name>" to [events]; [failOn] makes writes of names with that suffix throw. */
class RecordingStoreIo(private val events: MutableList<String>) : futbol.phone.store.StoreIo {
    val mem = MemoryStoreIo()
    var failOn: String? = null
    override fun readBytes(name: String) = mem.readBytes(name)
    override fun writeAtomic(name: String, bytes: ByteArray) {
        val f = failOn
        if (f != null && name.endsWith(f)) throw IOException("disk full")
        mem.writeAtomic(name, bytes)
        events += "write $name"
    }
    override fun list() = mem.list()
    override fun delete(name: String) = mem.delete(name)
}

/** A [MatchItem] with fixed fields; [readCount] counts asset reads. */
class FakeMatchItem(
    override val path: String,
    private val bytes: ByteArray?,
    override val declaredSize: Int? = bytes?.size,
    override val sha256: String? = bytes?.let { MatchIntake.sha256Hex(it) },
    override val sourceNode: String? = "watch-node",
    private val failRead: Boolean = false,
) : MatchItem {
    var readCount = 0
    override val uri: String get() = "wear://$sourceNode$path"
    override val hasAsset: Boolean get() = bytes != null
    override fun readAsset(limit: Int): ByteArray {
        readCount++
        if (failRead) throw IOException("fd")
        return bytes!!.copyOf(minOf(limit, bytes.size))
    }
}

/** Runs the block inline (plain JVM tests). */
object InlineMainRunner : MainRunner {
    override fun <T : Any> call(timeoutMs: Long, block: () -> T): T = block()
}
