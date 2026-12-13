package futbol.phone.sync

import futbol.core.Logger
import futbol.core.record.MatchRecordCodec
import futbol.phone.PhoneSyncContract
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import java.io.IOException
import java.security.MessageDigest

/**
 * One `/futbol/match/<id>` data item as the intake sees it (no Android types). [bytes] is the asset
 * read bounded at [PhoneSyncContract.MAX_RECORD_BYTES] + 1, or null when the listener did not read it
 * (asset missing, declared size over the limit, or the read failed: [readFailed]).
 */
class Incoming(
    val id: String,
    val hasAsset: Boolean,
    val declaredSize: Int?,
    val sha256: String?,
    val bytes: ByteArray?,
    val readFailed: Boolean = false,
)

/** What the listener sends and does for one item (plan D4 steps 7 and 8). */
sealed class Outcome {
    /** Send `/futbol/ack/<id>`, delete the item, then enqueue the Health Connect write when [enqueue]. */
    data class Ack(val enqueue: Boolean) : Outcome()

    /** Send `/futbol/reject/<id>` with [reason] (≤ 200 chars) and delete the item. */
    data class Reject(val reason: String) : Outcome()

    /** Send nothing; delete the item when [deleteItem] (a malformed id has nothing to ack). */
    data class Ignore(val deleteItem: Boolean) : Outcome()

    /** Send nothing and keep the item: the watch re-puts it on its next trigger (store or read failure). */
    object Retry : Outcome() {
        override fun toString() = "Retry"
    }
}

/**
 * Plan D4 steps 2 to 6 over the [MatchStore]: duplicate re-ack, asset checks, Core decode and
 * validation, then the record and its `pending:new` state are written before the outcome says ack
 * (finding 6). Runs on the main thread (D1, Requirement 16.3). Logs carry the id's first 8 chars,
 * sizes and rule names only (Requirement 15.4).
 */
class MatchIntake(private val store: MatchStore, private val log: Logger) {

    fun handle(item: Incoming): Outcome {
        val id = item.id
        if (!MatchStore.isValidId(id)) {
            log.w(TAG, "bad id")
            return Outcome.Ignore(deleteItem = true)
        }
        val short = id.take(8)
        if (store.has(id)) return duplicate(id, short)
        if (!item.hasAsset) return reject(short, "no asset")
        val declared = item.declaredSize ?: return reject(short, "size mismatch")
        if (declared > MAX || declared < 0) return reject(short, "too large")
        if (item.readFailed) {
            log.w(TAG, "asset read failed $short")
            return Outcome.Retry
        }
        val bytes = item.bytes ?: return reject(short, "no asset")
        if (bytes.size > MAX) return reject(short, "too large")
        if (bytes.size != declared) return reject(short, "size mismatch")
        if (item.sha256 != sha256Hex(bytes)) return reject(short, "sha256 mismatch")
        val record = when (val d = MatchRecordCodec.decode(bytes)) {
            is MatchRecordCodec.Decoded.Rejected -> return reject(short, d.rule)
            is MatchRecordCodec.Decoded.Ok -> d.record
        }
        if (record.id != id) return reject(short, "id mismatch")
        if (record.app == GARMIN || record.importRef != null) return reject(short, "import not synced")
        try {
            store.put(id, bytes)
            store.setHealthState(id, HealthState.PENDING_NEW)
        } catch (e: IOException) {
            log.e(TAG, "store failed $short: ${e.javaClass.simpleName}")
            return Outcome.Retry
        }
        log.i(TAG, "stored $short size=${bytes.size}")
        return Outcome.Ack(enqueue = true)
    }

    /** D4 step 2: ack again, no decode, no second write; repair a missing `.health` of a synced record. */
    private fun duplicate(id: String, short: String): Outcome {
        val record = store.get(id)
        if (record != null && record.app != GARMIN && record.importRef == null && store.healthState(id) == null) {
            try {
                store.setHealthState(id, HealthState.PENDING_NEW)
            } catch (e: IOException) {
                // The record is stored, so the ack stands; the foreground retry treats a synced
                // record with no `.health` as pending (D6).
                log.e(TAG, "state repair failed $short: ${e.javaClass.simpleName}")
            }
        }
        log.i(TAG, "duplicate $short")
        return Outcome.Ack(enqueue = false)
    }

    private fun reject(short: String, reason: String): Outcome {
        val r = reason.take(PhoneSyncContract.MAX_REASON_CHARS)
        log.w(TAG, "reject $short: $r")
        return Outcome.Reject(r)
    }

    companion object {
        private const val TAG = "Intake"
        private const val GARMIN = "garmin"
        private const val MAX = PhoneSyncContract.MAX_RECORD_BYTES

        /** Lowercase hex SHA-256, the form the watch sends (`%02x`). */
        fun sha256Hex(bytes: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    }
}
