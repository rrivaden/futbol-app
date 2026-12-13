package futbol.wear.settings
import android.content.Context
import com.google.android.gms.wearable.DataMap
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import futbol.core.Logger
import futbol.wear.sync.WatchContract
/** Real [SettingsPort] over `Wearable.getDataClient`: puts `/futbol/settings/report` with `setUrgent()`. */
class WearSettingsPort(context: Context, private val log: Logger) : SettingsPort {
    private val app = context.applicationContext
    // Created on first use: a failure to reach Play services is caught by SettingsInbox.
    private val data by lazy { Wearable.getDataClient(app) }
    override fun reportPut(bytes: ByteArray, appliedSeq: Long) {
        val req = PutDataMapRequest.create(WatchContract.SETTINGS_REPORT_PATH)
        req.dataMap.putByteArray(WatchContract.KEY_JSON, bytes)
        req.dataMap.putLong(WatchContract.KEY_SEQ, appliedSeq)
        data.putDataItem(req.asPutDataRequest().setUrgent())
            .addOnFailureListener { e -> log.w(TAG, "report put failed: ${e.javaClass.simpleName}") }
    }
    private companion object { const val TAG = "SettingsPort" }
}
/** The push item's `json` bytes, or null when the DataMap has none. */
fun pushBytes(map: DataMap): ByteArray? = map.getByteArray(WatchContract.KEY_JSON)
/**
 * Routes a received push (main thread): to the [active] inbox of the running MatchService, which
 * applies it at once when idle and reports, or, with no service, into `settings-pending.json` only.
 */
object SettingsWiring {
    /** Set by MatchService.onCreate, cleared in onDestroy. Main thread only. */
    var active: SettingsInbox? = null
    fun store(context: Context, log: Logger) = PendingStore(java.io.File(context.filesDir, PendingStore.FILE), log)
    fun onPush(context: Context, bytes: ByteArray, log: Logger): Boolean =
        active?.onPush(bytes) ?: SettingsInbox.storeOnly(bytes, store(context, log), log)
}
