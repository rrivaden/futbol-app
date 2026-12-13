package futbol.phone.store
import futbol.core.Logger
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import java.io.IOException
import java.util.UUID
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
/**
 * The companion's local Match store (phase 6 phone plan D2), one flat directory:
 * - `<id>.json`: the Match_Record bytes (the bytes received for synced records, `encode` output
 *   for imports);
 * - `<id>.health`: one line, [HealthState.WRITTEN] or `pending:<reason>`; absent for imports and
 *   for records with no Health Connect state yet.
 *
 * Every id passes the canonical lowercase UUID check before a file name is built from it, so no
 * path traversal. Writes are atomic ([StoreIo.writeAtomic]) and serialised by one lock, so the
 * main thread and the Health Connect coroutine never interleave on a file. A leftover `*.tmp` is
 * deleted when the store opens. Files that fail [MatchRecordCodec.decode] are skipped with a W log
 * naming the rule only (Requirement 15.4: no record content in logs).
 */
class MatchStore(private val io: StoreIo, private val log: Logger) {
    private val lock = ReentrantLock()
    private val counter = MutableStateFlow(0L)
    /** Incremented after every change; screens re-read the store when it moves. */
    val changes: StateFlow<Long> = counter.asStateFlow()
    /** id → fitActivityId (null for synced records); filled by [records]. */
    private val importRefs = HashMap<String, String?>()
    private var scanned = false
    init {
        lock.withLock {
            io.list().filter { it.endsWith(TMP_SUFFIX) }.forEach { io.delete(it) }
        }
    }
    fun has(id: String): Boolean = isValidId(id) && lock.withLock { (id + JSON) in io.list() }
    /** The stored bytes of [id], or null when absent or the id is not valid. */
    fun getBytes(id: String): ByteArray? {
        if (!isValidId(id)) return null
        return lock.withLock { runCatching { io.readBytes(id + JSON) }.getOrNull() }
    }
    /** The decoded record of [id], or null when absent, unreadable or rejected by the codec. */
    fun get(id: String): MatchRecord? {
        val bytes = getBytes(id) ?: return null
        return decode(id, bytes)
    }
    /** Ids of every stored record that decodes, sorted. */
    fun listIds(): List<String> = records().map { it.id }
    /** Every stored record that decodes and whose id matches its file name, sorted by id. */
    fun records(): List<MatchRecord> = lock.withLock {
        val out = ArrayList<MatchRecord>()
        for (id in jsonIds()) {
            val bytes = runCatching { io.readBytes(id + JSON) }.getOrNull() ?: continue
            val r = decode(id, bytes) ?: continue
            importRefs[id] = r.importRef?.fitActivityId
            out.add(r)
        }
        scanned = true
        out
    }
    /** Stores [bytes] as the record of [id], replacing any earlier one. */
    @Throws(IOException::class)
    fun put(id: String, bytes: ByteArray) {
        requireValid(id)
        lock.withLock {
            io.writeAtomic(id + JSON, bytes)
            importRefs.remove(id)
            scanned = false
        }
        counter.value++
    }
    /** Removes the record of [id] and its Health Connect state (never Health Connect itself). */
    fun delete(id: String): Boolean {
        if (!isValidId(id)) return false
        val gone = lock.withLock {
            val r = io.delete(id + JSON)
            io.delete(id + HEALTH)
            importRefs.remove(id)
            r
        }
        if (gone) counter.value++
        return gone
    }
    /** Id of the stored import of FIT activity [fitId], or null. */
    fun findByFitActivityId(fitId: String): String? = lock.withLock {
        if (!scanned) records()
        importRefs.entries.firstOrNull { it.value == fitId }?.key
    }
    /** The Health Connect state of [id], or null when there is none (no file). */
    fun healthState(id: String): String? {
        if (!isValidId(id)) return null
        return lock.withLock {
            runCatching { io.readBytes(id + HEALTH) }.getOrNull()?.toString(Charsets.UTF_8)?.trim()?.ifEmpty { null }
        }
    }
    @Throws(IOException::class)
    fun setHealthState(id: String, state: String) {
        requireValid(id)
        require(HealthState.isValid(state)) { "bad health state" }
        lock.withLock { io.writeAtomic(id + HEALTH, (state + "\n").toByteArray(Charsets.UTF_8)) }
        counter.value++
    }
    private fun jsonIds(): List<String> =
        io.list().filter { it.endsWith(JSON) }.map { it.removeSuffix(JSON) }.filter { isValidId(it) }.sorted()
    private fun decode(id: String, bytes: ByteArray): MatchRecord? =
        when (val d = MatchRecordCodec.decode(bytes)) {
            is MatchRecordCodec.Decoded.Ok ->
                if (d.record.id == id) d.record else { log.w(TAG, "skipped ${id.take(8)}: id mismatch"); null }
            is MatchRecordCodec.Decoded.Rejected -> { log.w(TAG, "skipped ${id.take(8)}: ${d.rule}"); null }
        }
    private fun requireValid(id: String) = require(isValidId(id)) { "bad match id" }
    companion object {
        const val DIR = "matches"
        const val JSON = ".json"
        const val HEALTH = ".health"
        const val TMP_SUFFIX = FileStoreIo.TMP_SUFFIX
        private const val TAG = "MatchStore"
        /** Canonical lowercase UUID (the Wear `Outbox.isValidId` rule: a `UUID.fromString` round-trip). */
        fun isValidId(id: String): Boolean =
            id.length == 36 && runCatching { UUID.fromString(id).toString() == id }.getOrDefault(false)
    }
}
/** Values of the `<id>.health` file (plan D2, D5). */
object HealthState {
    const val WRITTEN = "written"
    const val PENDING_PREFIX = "pending:"
    const val PENDING_NEW = "pending:new"
    const val PENDING_PERMISSION = "pending:permission"
    const val PENDING_UNAVAILABLE = "pending:unavailable"
    const val PENDING_ERROR = "pending:error"
    fun isPending(state: String?): Boolean = state != null && state.startsWith(PENDING_PREFIX)
    /**
     * `written`, or `pending:` and a short reason of ASCII letters, digits, `.`, `_`, `-` or `:`
     * (so `pending:error:IOException` fits; no newline can enter the one-line file).
     */
    fun isValid(state: String): Boolean =
        state == WRITTEN || (state.startsWith(PENDING_PREFIX) && state.length in 9..120 &&
            state.substring(PENDING_PREFIX.length).all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it in "._-:" })
}
