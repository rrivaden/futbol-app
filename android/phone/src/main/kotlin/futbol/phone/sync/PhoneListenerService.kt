package futbol.phone.sync

import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.WearableListenerService
import futbol.phone.PhoneApp
import futbol.phone.PhoneSyncContract

/**
 * Data Layer listener of the Android_Companion (plan D1, D4). Thin shell: each `TYPE_CHANGED`
 * `/futbol/match/<id>` event is handled synchronously by [MatchSyncProcessor] on this callback
 * thread (no executor); only the Core decode and the store step go to the main thread. The settings
 * report (`/futbol/settings/report`) belongs to task 6.30 ([SettingsReportReceiver]).
 */
class PhoneListenerService : WearableListenerService() {

    private val app: PhoneApp get() = application as PhoneApp

    private val processor: MatchSyncProcessor by lazy {
        MatchSyncProcessor(
            intake = MatchIntake(app.store, app.log),
            messages = WearableMessagePort(this),
            data = WearableDataPort(this),
            healthQueue = { app.healthWriteQueue },
            main = HandlerMainRunner(),
            log = app.log,
        )
    }

    private val assetReader by lazy { WearableAssetReader(this) }

    override fun onDataChanged(events: DataEventBuffer) {
        for (ev in events) {
            if (ev.type != DataEvent.TYPE_CHANGED) continue
            val item = ev.dataItem
            val path = item.uri.path ?: continue
            if (path.startsWith(PhoneSyncContract.MATCH_PREFIX)) processor.process(DataItemMatchItem(item, assetReader))
        }
    }
}
