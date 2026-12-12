package futbol.wear.sync

import android.content.Context
import android.net.Uri
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import futbol.core.Logger
import futbol.core.TimeSource
import java.security.MessageDigest

/**
 * Watch ↔ phone sync contract on the Data Layer (design "Wear OS → Android", "Android identity,
 * signing and sync retry", validation row "Data Layer / WatchConnectivity messages"). The
 * Android_Companion's `PhoneListenerService` (phase 6) implements the other side.
 *
 * - Watch → phone: data item at `/futbol/match/<id>` (id: canonical lowercase UUID, the Outbox id),
 *   put with `setUrgent()`. DataMap: `record` = Asset of the Match_Record JSON bytes, `size` = Int
 *   byte count, `sha256` = lowercase hex of the bytes, `sentAtMs` = Long `epochMs()` of this put
 *   (so every re-put is a changed item and is delivered again).
 * - Phone → watch: message `/futbol/ack/<id>` (stored, or already stored) or `/futbol/reject/<id>`
 *   with payload = UTF-8 reason (the first failing validator rule), ≤ [MAX_REASON_CHARS] chars.
 *   The ack payload is ignored but must also respect [MAX_PAYLOAD_BYTES].
 * - Capability: the phone declares `futbol_phone`.
 */
object SyncContract {
    const val MATCH_PREFIX = "/futbol/match/"
    const val ACK_PREFIX = "/futbol/ack/"
    const val REJECT_PREFIX = "/futbol/reject/"
    const val CAPABILITY_PHONE = "futbol_phone"
    const val KEY_RECORD = "record"
    const val KEY_SIZE = "size"
    const val KEY_SHA256 = "sha256"
    const val KEY_SENT_AT = "sentAtMs"
    const val MAX_PAYLOAD_BYTES = 1024
    const val MAX_REASON_CHARS = 200

    fun matchPath(id: String) = MATCH_PREFIX + id

    fun sha256Hex(b: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }
}

/** One data item put by [DataLayerSync]; the fake Data Layer records these. */
data class MatchItem(val path: String, val record: ByteArray, val size: Int, val sha256: String, val sentAtMs: Long, val urgent: Boolean)

/**
 * The small, fakeable surface of `DataClient` that sync needs. Callbacks run on the main thread
 * (the `Task` default executor), so the [Outbox] stays single-threaded.
 */
interface DataLayerPort {
    fun putMatch(item: MatchItem, done: (Boolean) -> Unit)
    fun deleteMatch(path: String)
}

/** Real port over `Wearable.getDataClient`. */
class WearableDataLayer(context: Context, private val log: Logger) : DataLayerPort {
    private val data = Wearable.getDataClient(context.applicationContext)

    override fun putMatch(item: MatchItem, done: (Boolean) -> Unit) {
        val req = PutDataMapRequest.create(item.path)
        req.dataMap.putAsset(SyncContract.KEY_RECORD, Asset.createFromBytes(item.record))
        req.dataMap.putInt(SyncContract.KEY_SIZE, item.size)
        req.dataMap.putString(SyncContract.KEY_SHA256, item.sha256)
        req.dataMap.putLong(SyncContract.KEY_SENT_AT, item.sentAtMs)
        val put = req.asPutDataRequest()
        if (item.urgent) put.setUrgent()
        data.putDataItem(put)
            .addOnSuccessListener { done(true) }
            .addOnFailureListener { e -> log.w(TAG, "put failed: ${e.javaClass.simpleName}"); done(false) }
    }

    override fun deleteMatch(path: String) {
        val uri = Uri.Builder().scheme("wear").path(path).build()
        data.deleteDataItems(uri).addOnFailureListener { e -> log.w(TAG, "delete failed: ${e.javaClass.simpleName}") }
    }

    private companion object { const val TAG = "DataLayer" }
}

/**
 * Sends the Outbox on the retry rule (Requirements 9.2, 9.4, 9.5): every `pending` or `sent`
 * (unacked) record is re-put on each trigger (MatchService start, each PreMatch display,
 * `futbol_phone` reachable), which also covers a lost ack. `held` and `rejected` are never sent;
 * an empty outbox sends nothing. Main thread only.
 */
class DataLayerSync(
    private val outbox: Outbox,
    private val port: DataLayerPort,
    private val time: TimeSource,
    private val log: Logger,
) {
    /** Puts every record of [Outbox.toSend]; returns how many puts were started. */
    fun resendPending(): Int {
        val ids = outbox.toSend()
        var started = 0
        for (id in ids) {
            val bytes = outbox.read(id) ?: continue
            val item = MatchItem(
                path = SyncContract.matchPath(id),
                record = bytes,
                size = bytes.size,
                sha256 = SyncContract.sha256Hex(bytes),
                sentAtMs = time.epochMs(),
                urgent = true,
            )
            started++
            port.putMatch(item) { ok -> if (ok) outbox.markSent(id) }
        }
        if (started > 0) log.i(TAG, "re-sent $started record(s)")
        return started
    }

    /** `/futbol/ack/<id>` for a known id: deletes the record and the data item. */
    fun onAck(id: String): Boolean {
        if (!outbox.ack(id)) return false
        port.deleteMatch(SyncContract.matchPath(id))
        return true
    }

    /** `/futbol/reject/<id>`: the record is kept as `rejected` and never re-sent. */
    fun onReject(id: String, reason: String): Boolean {
        val ok = outbox.markRejected(id)
        if (ok) log.w(TAG, "record rejected by phone: ${reason.take(SyncContract.MAX_REASON_CHARS)}")
        return ok
    }

    private companion object { const val TAG = "DataLayerSync" }
}

/**
 * Validates and dispatches `/futbol/ack/<id>` and `/futbol/reject/<id>` messages and
 * `futbol_phone` capability changes for [OutboxListenerService]. An invalid message (unknown path,
 * malformed id, oversize payload, unknown id, reason too long or not UTF-8) is ignored with a W log.
 */
class OutboxMessageHandler(private val outbox: Outbox, private val sync: DataLayerSync, private val log: Logger) {

    enum class Result { ACKED, REJECTED, IGNORED }

    fun onMessage(path: String, payload: ByteArray?): Result {
        val data = payload ?: ByteArray(0)
        val (kind, id) = when {
            path.startsWith(SyncContract.ACK_PREFIX) -> "ack" to path.removePrefix(SyncContract.ACK_PREFIX)
            path.startsWith(SyncContract.REJECT_PREFIX) -> "reject" to path.removePrefix(SyncContract.REJECT_PREFIX)
            else -> return ignore("unknown path")
        }
        if (!Outbox.isValidId(id)) return ignore("malformed id")
        if (data.size > SyncContract.MAX_PAYLOAD_BYTES) return ignore("payload too large")
        val state = outbox.state(id)
        if (state == null || state == OutboxState.HELD) return ignore("unknown id")
        return if (kind == "ack") {
            if (sync.onAck(id)) Result.ACKED else ignore("ack not applied")
        } else {
            val reason = decodeReason(data) ?: return ignore("bad reason")
            if (sync.onReject(id, reason)) Result.REJECTED else ignore("reject not applied")
        }
    }

    /** `futbol_phone` capability changed: re-send when at least one phone node is reachable. */
    fun onCapabilityChanged(name: String, reachableNodes: Int): Int {
        if (name != SyncContract.CAPABILITY_PHONE || reachableNodes == 0) return 0
        return sync.resendPending()
    }

    private fun decodeReason(b: ByteArray): String? {
        val decoder = Charsets.UTF_8.newDecoder()
        val s = runCatching { decoder.decode(java.nio.ByteBuffer.wrap(b)).toString() }.getOrNull() ?: return null
        return s.takeIf { it.length <= SyncContract.MAX_REASON_CHARS }
    }

    private fun ignore(why: String): Result {
        log.w(TAG, "message ignored: $why")
        return Result.IGNORED
    }

    private companion object { const val TAG = "OutboxListener" }
}
