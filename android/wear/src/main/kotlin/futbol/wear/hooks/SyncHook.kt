package futbol.wear.hooks

import futbol.wear.sync.DataLayerSync
import futbol.wear.sync.SyncWiring

/**
 * Outbox re-send triggers owned by MatchService (Requirements 9.2, 9.4, design retry rule):
 * every unacked record is re-put on service start and on each PreMatch display; the third
 * trigger, `futbol_phone` reachable, is `OutboxListenerService.onCapabilityChanged`. An empty
 * outbox sends nothing. The Data Layer client is created on first use, and a failure to reach
 * Play services is logged and never stops the Match flow.
 */
class SyncHook internal constructor(private val host: MatchHost, private val make: () -> DataLayerSync) {
    constructor(host: MatchHost) : this(host, { SyncWiring.sync(host.context, host.log) })

    private var sync: DataLayerSync? = null

    fun onServiceStart() = resend()

    fun onPreMatchShown() = resend()

    private fun resend() {
        try {
            val s = sync ?: make().also { sync = it }
            s.resendPending()
        } catch (e: RuntimeException) {
            host.log.w(TAG, "re-send skipped: ${e.javaClass.simpleName}")
        }
    }

    private companion object { const val TAG = "SyncHook" }
}
