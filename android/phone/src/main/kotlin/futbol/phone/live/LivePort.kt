package futbol.phone.live

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.core.net.toUri
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.Wearable
import futbol.core.Logger
import futbol.phone.PhoneSyncContract

/** Live view messages (plan D10). Callbacks arrive on the main thread. */
interface LivePort {
    fun sendOpen()

    fun sendClose()

    fun addStatusListener(onStatus: (ByteArray) -> Unit)

    fun removeStatusListener()
}

/**
 * Real [LivePort]: `sendMessage` of `/futbol/live/open` or `/futbol/live/close` (empty payload) to
 * every reachable `futbol_watch` node, and a `MessageClient` listener for the `/futbol/live/status`
 * prefix while the screen is resumed (no manifest filter, plan D10).
 */
class WearableLivePort(context: Context, private val log: Logger) : LivePort {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val messages by lazy { Wearable.getMessageClient(app) }
    private val capabilities by lazy { Wearable.getCapabilityClient(app) }
    private var listener: MessageClient.OnMessageReceivedListener? = null

    override fun sendOpen() = send(PhoneSyncContract.LIVE_OPEN_PATH)

    override fun sendClose() = send(PhoneSyncContract.LIVE_CLOSE_PATH)

    private fun send(path: String) {
        try {
            capabilities.getCapability(PhoneSyncContract.CAPABILITY_WATCH, CapabilityClient.FILTER_REACHABLE)
                .addOnSuccessListener { info ->
                    for (n in info.nodes) {
                        messages.sendMessage(n.id, path, ByteArray(0))
                            .addOnFailureListener { e -> log.d(TAG, "send failed: ${e.javaClass.simpleName}") }
                    }
                }
                .addOnFailureListener { e -> log.d(TAG, "capability failed: ${e.javaClass.simpleName}") }
        } catch (e: Exception) {
            log.d(TAG, "send failed: ${e.javaClass.simpleName}")
        }
    }

    override fun addStatusListener(onStatus: (ByteArray) -> Unit) {
        removeStatusListener()
        val l = MessageClient.OnMessageReceivedListener { e ->
            val data = e.data
            main.post { onStatus(data) }
        }
        listener = l
        try {
            messages.addListener(l, ("wear://*" + PhoneSyncContract.LIVE_STATUS_PATH).toUri(), MessageClient.FILTER_PREFIX)
        } catch (e: Exception) {
            log.d(TAG, "listener failed: ${e.javaClass.simpleName}")
        }
    }

    override fun removeStatusListener() {
        val l = listener ?: return
        listener = null
        try {
            messages.removeListener(l)
        } catch (e: Exception) {
            log.d(TAG, "remove failed: ${e.javaClass.simpleName}")
        }
    }

    private companion object { const val TAG = "LivePort" }
}
