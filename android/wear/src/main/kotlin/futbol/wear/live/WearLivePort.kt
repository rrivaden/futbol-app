package futbol.wear.live
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.core.net.toUri
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.Wearable
import futbol.core.Logger
import futbol.wear.sync.SyncContract
import futbol.wear.sync.WatchContract
/**
 * Real [LivePort]: a `MessageClient` listener for the `/futbol/live/` prefix while MatchService
 * exists (no manifest filter, so nothing is received when it does not), `CapabilityClient` for the
 * reachable `futbol_phone` nodes, `sendMessage` for each status. Events are posted to the main thread.
 */
class WearLivePort(context: Context, private val log: Logger) : LivePort {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val messages by lazy { Wearable.getMessageClient(app) }
    private val capabilities by lazy { Wearable.getCapabilityClient(app) }
    private var listener: MessageClient.OnMessageReceivedListener? = null
    override fun addLeaseListener(onMessage: (path: String) -> Unit) {
        val l = MessageClient.OnMessageReceivedListener { e ->
            val path = e.path
            main.post { onMessage(path) }
        }
        listener = l
        messages.addListener(l, ("wear://*" + WatchContract.LIVE_PREFIX).toUri(), MessageClient.FILTER_PREFIX)
    }
    override fun removeLeaseListener() {
        val l = listener ?: return
        listener = null
        messages.removeListener(l)
    }
    override fun sendStatus(bytes: ByteArray, done: (Boolean) -> Unit) {
        capabilities.getCapability(SyncContract.CAPABILITY_PHONE, CapabilityClient.FILTER_REACHABLE)
            .addOnSuccessListener { info ->
                if (info.nodes.isEmpty()) done(false)
                for (n in info.nodes) {
                    messages.sendMessage(n.id, WatchContract.LIVE_STATUS, bytes)
                        .addOnFailureListener { e -> log.d(TAG, "status send failed: ${e.javaClass.simpleName}"); done(false) }
                }
            }
            .addOnFailureListener { done(false) }
    }
    private companion object { const val TAG = "LivePort" }
}
