package futbol.phone.settings

import android.content.Context
import android.net.Uri
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import futbol.core.Logger
import futbol.core.TimeSource
import futbol.phone.PhoneApp
import futbol.phone.PhoneSyncContract
import futbol.phone.store.FileStoreIo
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * The Data Layer side of Settings_Push (plan D9). [putPush] and [deletePush] only start the call;
 * [readReport] and [watchReachable] block, so they are called off the main thread.
 */
interface SettingsDataPort {
    /** Puts `/futbol/settings/push` (DataMap `json` + `seq`) with `setUrgent()`. */
    fun putPush(bytes: ByteArray, seq: Long)

    fun deletePush()

    /** The `json` bytes of the `/futbol/settings/report` item, or null when the Data Layer has none. */
    fun readReport(): ByteArray?

    /** True when a `futbol_watch` node is reachable. */
    fun watchReachable(): Boolean
}

/** Real [SettingsDataPort] over `Wearable.getDataClient` and `getCapabilityClient`. */
class WearableSettingsDataPort(context: Context, private val log: Logger) : SettingsDataPort {
    private val app = context.applicationContext
    private val data by lazy { Wearable.getDataClient(app) }
    private val capabilities by lazy { Wearable.getCapabilityClient(app) }

    override fun putPush(bytes: ByteArray, seq: Long) {
        try {
            val req = PutDataMapRequest.create(PhoneSyncContract.SETTINGS_PUSH_PATH)
            req.dataMap.putByteArray(PhoneSyncContract.KEY_SETTINGS_JSON, bytes)
            req.dataMap.putLong(PhoneSyncContract.KEY_SETTINGS_SEQ, seq)
            data.putDataItem(req.asPutDataRequest().setUrgent())
                .addOnFailureListener { e -> log.w(TAG, "push put failed: ${e.javaClass.simpleName}") }
        } catch (e: Exception) {
            log.w(TAG, "push put failed: ${e.javaClass.simpleName}")
        }
    }

    override fun deletePush() {
        try {
            data.deleteDataItems(uri(PhoneSyncContract.SETTINGS_PUSH_PATH))
                .addOnFailureListener { e -> log.w(TAG, "push delete failed: ${e.javaClass.simpleName}") }
        } catch (e: Exception) {
            log.w(TAG, "push delete failed: ${e.javaClass.simpleName}")
        }
    }

    override fun readReport(): ByteArray? = try {
        val buf = Tasks.await(data.getDataItems(uri(PhoneSyncContract.SETTINGS_REPORT_PATH)), TIMEOUT_S, TimeUnit.SECONDS)
        try {
            buf.firstOrNull()?.let { DataMapItem.fromDataItem(it).dataMap.getByteArray(PhoneSyncContract.KEY_SETTINGS_JSON) }
        } finally {
            buf.release()
        }
    } catch (e: Exception) {
        log.w(TAG, "report read failed: ${e.javaClass.simpleName}")
        null
    }

    override fun watchReachable(): Boolean = try {
        Tasks.await(
            capabilities.getCapability(PhoneSyncContract.CAPABILITY_WATCH, CapabilityClient.FILTER_REACHABLE),
            TIMEOUT_S, TimeUnit.SECONDS,
        ).nodes.isNotEmpty()
    } catch (e: Exception) {
        log.d(TAG, "capability failed: ${e.javaClass.simpleName}")
        false
    }

    private fun uri(path: String): Uri = Uri.Builder().scheme("wear").path(path).build()

    private companion object {
        const val TAG = "SettingsPort"
        const val TIMEOUT_S = 5L
    }
}

/** The one [SettingsSync] of the process, shared by the screen and the listener service. */
object SettingsWiring {
    @Volatile private var sync: SettingsSync? = null

    fun sync(context: Context): SettingsSync = sync ?: synchronized(this) {
        sync ?: run {
            val app = context.applicationContext as PhoneApp
            val time = object : TimeSource {
                override fun nowMs(): Long = android.os.SystemClock.elapsedRealtime()
                override fun epochMs(): Long = System.currentTimeMillis()
            }
            SettingsSync(
                FileStoreIo(File(app.filesDir, SettingsSync.DIR)),
                WearableSettingsDataPort(app, app.log),
                time,
                app.log,
            ).also { sync = it }
        }
    }
}
