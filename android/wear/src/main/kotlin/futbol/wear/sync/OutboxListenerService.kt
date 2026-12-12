package futbol.wear.sync

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.android.gms.wearable.CapabilityInfo
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService
import futbol.core.Logger
import futbol.wear.platform.AndroidLogger
import futbol.wear.platform.AndroidTime
import java.io.File

/**
 * Receives `/futbol/ack/<id>`, `/futbol/reject/<id>` and `futbol_phone` capability changes even
 * when the app is closed (manifest filters from task 5.1). Validation and dispatch live in
 * [OutboxMessageHandler]; Play services calls these methods on a binder thread, so each event is
 * posted to the main thread, where every Outbox user runs.
 */
class OutboxListenerService : WearableListenerService() {
    private val main = Handler(Looper.getMainLooper())

    override fun onMessageReceived(event: MessageEvent) {
        val path = event.path
        val data = event.data
        main.post { SyncWiring.handler(this).onMessage(path, data) }
    }

    override fun onCapabilityChanged(info: CapabilityInfo) {
        val name = info.name
        val reachable = info.nodes.size
        main.post { SyncWiring.handler(this).onCapabilityChanged(name, reachable) }
    }
}

/** Builds the real sync objects over `filesDir/outbox` and the Wearable Data Layer. */
object SyncWiring {
    fun outbox(context: Context, log: Logger = AndroidLogger) = Outbox(File(context.filesDir, Outbox.DIR), log)

    fun sync(context: Context, log: Logger = AndroidLogger) =
        DataLayerSync(outbox(context, log), WearableDataLayer(context, log), AndroidTime, log)

    fun handler(context: Context, log: Logger = AndroidLogger): OutboxMessageHandler {
        val outbox = outbox(context, log)
        return OutboxMessageHandler(outbox, DataLayerSync(outbox, WearableDataLayer(context, log), AndroidTime, log), log)
    }
}
