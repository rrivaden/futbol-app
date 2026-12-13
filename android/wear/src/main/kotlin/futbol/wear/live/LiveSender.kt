package futbol.wear.live
import futbol.core.Logger
import futbol.core.MatchController
import futbol.core.SettingsModel
import futbol.core.TimeSource
import futbol.core.live.LiveScheduler
import futbol.core.live.LiveStatusBuilder
import futbol.core.live.LiveStatusCodec
import futbol.wear.sync.WatchContract
/** The fakeable Data Layer surface of [LiveSender]. Callbacks run on the main thread. */
interface LivePort {
    /** Sends a `/futbol/live/status` message to every reachable `futbol_phone` node; [done] false when none got it. */
    fun sendStatus(bytes: ByteArray, done: (Boolean) -> Unit)
    /** Starts delivering the path of each `/futbol/live/` message to [onMessage]. */
    fun addLeaseListener(onMessage: (path: String) -> Unit)
    fun removeLeaseListener()
}
/**
 * Live view, watch side (design "Live match view"; Requirements 19.1 to 19.3). Owns one Core
 * [LiveScheduler]: each `/futbol/live/open` or `close` message is a lease event, and [poll] runs on
 * every service tick and after every accepted intent. A due `seq` is built with
 * [LiveStatusBuilder], encoded with [LiveStatusCodec] and sent; a failed send is dropped (no queue,
 * no retry: the next due status replaces it). Created in MatchService.onCreate, [close]d in onDestroy.
 * Main thread only.
 */
class LiveSender(
    private val port: LivePort,
    private val controller: MatchController,
    private val settings: SettingsModel,
    private val time: TimeSource,
    private val log: Logger,
) {
    private val scheduler = LiveScheduler()
    private var listening = false
    fun start() {
        if (listening) return
        try {
            port.addLeaseListener { path -> onMessage(path) }
            listening = true
        } catch (e: RuntimeException) {
            log.w(TAG, "live listener not added: ${e.javaClass.simpleName}")
        }
    }
    fun close() {
        if (!listening) return
        listening = false
        try {
            port.removeLeaseListener()
        } catch (e: RuntimeException) {
            log.w(TAG, "live listener not removed: ${e.javaClass.simpleName}")
        }
    }
    /** A `/futbol/live/` message; unknown paths are ignored with a W log. */
    fun onMessage(path: String) {
        when (path) {
            WatchContract.LIVE_OPEN -> scheduler.onLease(true, time.nowMs())
            WatchContract.LIVE_CLOSE -> scheduler.onLease(false, time.nowMs())
            else -> {
                log.w(TAG, "live message ignored: unknown path")
                return
            }
        }
        poll()
    }
    /** Sends a status when the scheduler says one is due; returns its `seq`, or null. */
    fun poll(): Long? {
        val seq = scheduler.poll(LiveScheduler.Snapshot.of(controller), time.nowMs()) ?: return null
        val bytes = LiveStatusCodec.encode(LiveStatusBuilder.build(controller, settings, seq))
        try {
            port.sendStatus(bytes) { ok -> if (!ok) log.d(TAG, "live status $seq dropped") }
        } catch (e: RuntimeException) {
            log.d(TAG, "live status $seq dropped: ${e.javaClass.simpleName}")
        }
        return seq
    }
    private companion object { const val TAG = "LiveSender" }
}
