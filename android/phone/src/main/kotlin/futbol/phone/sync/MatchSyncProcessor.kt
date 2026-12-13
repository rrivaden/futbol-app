package futbol.phone.sync

import futbol.core.Logger
import futbol.phone.PhoneSyncContract
import futbol.phone.health.HealthWriteQueue
import futbol.phone.store.MatchStore

/**
 * Plan D1 and D4 for one `/futbol/match/<id>` item, on the listener's callback thread: read the
 * asset (bounded), run [MatchIntake] on the main thread and wait for it (at most [mainTimeoutMs]),
 * then send the ack or reject, delete the data item and enqueue the Health Connect write. Returns
 * only when all of that is done, so the item is never half-handled after the service is destroyed.
 * On a main-thread timeout nothing is sent or deleted: the watch re-puts and the duplicate path acks.
 */
class MatchSyncProcessor(
    private val intake: MatchIntake,
    private val messages: MessagePort,
    private val data: DataPort,
    private val healthQueue: () -> HealthWriteQueue,
    private val main: MainRunner,
    private val log: Logger,
    private val mainTimeoutMs: Long = MAIN_TIMEOUT_MS,
) {
    fun process(item: MatchItem) {
        if (!item.path.startsWith(PhoneSyncContract.MATCH_PREFIX)) return
        val id = item.path.removePrefix(PhoneSyncContract.MATCH_PREFIX)
        if (!MatchStore.isValidId(id)) {
            // Nothing to ack; the item would otherwise stay in the Data Layer for ever (finding 15g).
            log.w(TAG, "bad id")
            delete(item)
            return
        }
        val node = item.sourceNode
        if (node.isNullOrEmpty()) {
            log.w(TAG, "no source node ${id.take(8)}")
            return
        }
        val incoming = read(id, item)
        val outcome = try {
            main.call(mainTimeoutMs) { intake.handle(incoming) }
        } catch (e: RuntimeException) {
            log.e(TAG, "intake failed ${id.take(8)}: ${e.javaClass.simpleName}")
            return
        }
        if (outcome == null) {
            log.w(TAG, "main timeout ${id.take(8)}")
            return
        }
        when (outcome) {
            is Outcome.Ack -> {
                if (!messages.send(node, PhoneSyncContract.ackPath(id), ByteArray(0))) log.w(TAG, "ack send failed ${id.take(8)}")
                delete(item)
                if (outcome.enqueue) healthQueue().enqueue(id)
            }
            is Outcome.Reject -> {
                val payload = outcome.reason.take(PhoneSyncContract.MAX_REASON_CHARS).toByteArray(Charsets.UTF_8)
                if (!messages.send(node, PhoneSyncContract.rejectPath(id), payload)) log.w(TAG, "reject send failed ${id.take(8)}")
                delete(item)
            }
            is Outcome.Ignore -> if (outcome.deleteItem) delete(item)
            Outcome.Retry -> Unit
        }
    }

    private fun read(id: String, item: MatchItem): Incoming {
        val size = item.declaredSize
        val readable = item.hasAsset && size != null && size in 0..LIMIT
        var bytes: ByteArray? = null
        var failed = false
        if (readable) {
            try {
                bytes = item.readAsset(LIMIT + 1)
            } catch (e: Exception) {
                log.w(TAG, "asset read ${id.take(8)}: ${e.javaClass.simpleName}")
                failed = true
            }
        }
        return Incoming(id, item.hasAsset, size, item.sha256, bytes, readFailed = failed)
    }

    private fun delete(item: MatchItem) {
        if (!data.delete(item.uri)) log.w(TAG, "delete failed")
    }

    companion object {
        private const val TAG = "Sync"
        const val MAIN_TIMEOUT_MS = 10_000L
        private const val LIMIT = PhoneSyncContract.MAX_RECORD_BYTES
    }
}
