package futbol.phone.live

import futbol.core.Logger
import futbol.core.TimeSource
import futbol.core.live.LiveStatus
import futbol.core.live.LiveStatusCodec
import futbol.core.live.LiveView
import futbol.core.live.LiveViewModel

/**
 * Companion live client (plan D10, Requirement 19). Main thread only.
 *
 * [start] (screen resumed) resets the view and `lastSeq`, registers the status listener and sends
 * `open`; [tick] sends `open` again every [LEASE_MS]; [stop] (screen paused) sends `close` and
 * removes the listener. A status is decoded with `LiveStatusCodec`: `Rejected` is ignored with a
 * W log naming the rule, a `seq` not above `lastSeq` is ignored. After [LiveView.TIMEOUT_MS]
 * without a status the view is not connected and `lastSeq` goes back to 0, so a restarted watch
 * service (seq from 1 again) is shown (finding 11). [time] is the monotonic clock.
 */
class LiveClient(
    private val port: LivePort,
    private val time: TimeSource,
    private val log: Logger,
    private val onChange: () -> Unit = {},
) {
    private var open = false
    private var nextOpenAt = 0L
    private var lastSeq = 0L
    private var status: LiveStatus? = null
    private var receivedAt = 0L

    fun start() {
        if (open) return
        open = true
        if (lastSeq != 0L) log.i(TAG, "lastSeq reset on open: $lastSeq")
        lastSeq = 0
        status = null
        port.addStatusListener(::onStatus)
        port.sendOpen()
        nextOpenAt = time.nowMs() + LEASE_MS
    }

    fun tick() {
        if (!open) return
        val now = time.nowMs()
        if (now >= nextOpenAt) {
            port.sendOpen()
            nextOpenAt = now + LEASE_MS
        }
        checkTimeout(now)
    }

    fun stop() {
        if (!open) return
        open = false
        port.sendClose()
        port.removeStatusListener()
    }

    fun onStatus(bytes: ByteArray) {
        if (!open) return
        val s = when (val d = LiveStatusCodec.decode(bytes)) {
            is LiveStatusCodec.Decoded.Rejected -> {
                log.w(TAG, "status ignored: ${d.rule}")
                return
            }
            is LiveStatusCodec.Decoded.Ok -> d.status
        }
        val now = time.nowMs()
        checkTimeout(now)
        if (s.seq <= lastSeq) {
            log.d(TAG, "status ignored: seq ${s.seq} not above $lastSeq")
            return
        }
        status = s
        receivedAt = now
        lastSeq = s.seq
        onChange()
    }

    fun view(): LiveViewModel {
        val s = status
        return LiveView.present(s, if (s == null) 0L else time.nowMs() - receivedAt)
    }

    private fun checkTimeout(now: Long) {
        if (status != null && lastSeq != 0L && now - receivedAt >= LiveView.TIMEOUT_MS) {
            log.i(TAG, "lastSeq reset after timeout: $lastSeq")
            lastSeq = 0
        }
    }

    companion object {
        const val LEASE_MS = 10_000L
        private const val TAG = "LiveClient"
    }
}
