package futbol.spike.s5.phone

import android.os.Process
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.WearableListenerService
import com.google.android.gms.wearable.Wearable
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * Spike S5 phone side: on a data item at /futbol/match/<id> reads the asset (limit 4 MiB),
 * checks its size and SHA-256 against the data map, sends /futbol/ack/<id> (or /futbol/reject/<id>)
 * to the source node, and deletes the data item. Logs `RESULT key=value` lines with tag S5.
 */
class PhoneListenerService : WearableListenerService() {
    private fun r(line: String) = Log.i(TAG, "RESULT $line")

    override fun onCreate() {
        super.onCreate()
        r("phone.service_created=yes pid=${Process.myPid()}")
    }

    override fun onDataChanged(events: DataEventBuffer) {
        for (ev in events) {
            if (ev.type != DataEvent.TYPE_CHANGED) continue
            val item = ev.dataItem
            val path = item.uri.path ?: continue
            if (!path.startsWith("/futbol/match/")) continue
            val id = path.removePrefix("/futbol/match/")
            val source = item.uri.host ?: continue
            try {
                val map = DataMapItem.fromDataItem(item).dataMap
                val sentAt = map.getLong("sentAtMs")
                val asset = map.getAsset("record")
                val reason: String? = if (asset == null) "no asset" else null
                var ok = false
                var detail = reason ?: ""
                if (asset != null) {
                    val fd = Tasks.await(Wearable.getDataClient(this).getFdForAsset(asset), 60, TimeUnit.SECONDS)
                    val bytes = fd.inputStream.use { it.readNBytesCompat(LIMIT + 1) }
                    val sha = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
                    val sizeOk = bytes.size == map.getInt("size") && bytes.size <= LIMIT
                    val shaOk = sha == map.getString("sha256")
                    ok = sizeOk && shaOk
                    detail = "size=${bytes.size} size_ok=$sizeOk sha_ok=$shaOk"
                    r("phone.received=yes $detail delivery_ms=${System.currentTimeMillis() - sentAt}")
                }
                val kind = if (ok) "ack" else "reject"
                Tasks.await(Wearable.getMessageClient(this).sendMessage(source, "/futbol/$kind/$id", detail.toByteArray()), 30, TimeUnit.SECONDS)
                r("phone.sent=$kind")
                val n = Tasks.await(Wearable.getDataClient(this).deleteDataItems(item.uri), 30, TimeUnit.SECONDS)
                r("phone.deleted_items=$n")
            } catch (t: Throwable) {
                r("phone.error=${t.javaClass.simpleName}: ${t.message?.take(200)}")
            }
        }
    }

    private fun java.io.InputStream.readNBytesCompat(max: Int): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        val buf = ByteArray(64 * 1024)
        while (out.size() < max) {
            val n = read(buf, 0, minOf(buf.size, max - out.size()))
            if (n < 0) break
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }

    companion object {
        const val TAG = "S5"
        const val LIMIT = 4 * 1024 * 1024
    }
}
