package futbol.phone.sync

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.core.net.toUri
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.DataItem
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.Wearable
import futbol.phone.PhoneSyncContract
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Sends a Data Layer message; false on failure or timeout (plan 6.2). */
fun interface MessagePort {
    fun send(node: String, path: String, bytes: ByteArray): Boolean
}

/** Deletes the data item at [uri] (`wear://<node>/<path>`); false on failure or timeout. */
fun interface DataPort {
    fun delete(uri: String): Boolean
}

/** Reads an asset, at most [limit] bytes; throws on failure or timeout. */
fun interface AssetReader {
    fun read(asset: Asset, limit: Int): ByteArray
}

/** Runs a block on the main thread and waits for it (plan D1); null on timeout. */
interface MainRunner {
    fun <T : Any> call(timeoutMs: Long, block: () -> T): T?
}

/** One `/futbol/match/<id>` data item, without Play services types (so the processor is testable). */
interface MatchItem {
    val uri: String
    val path: String
    /** The node that put the item (`uri.host`), where ack and reject go. */
    val sourceNode: String?
    val hasAsset: Boolean
    val declaredSize: Int?
    val sha256: String?
    /** Reads the asset, at most [limit] bytes; throws on failure. */
    fun readAsset(limit: Int): ByteArray
}

/** [MainRunner] over the main [Looper]; runs inline when already on main (no self-deadlock). */
class HandlerMainRunner(private val handler: Handler = Handler(Looper.getMainLooper())) : MainRunner {
    override fun <T : Any> call(timeoutMs: Long, block: () -> T): T? {
        if (Looper.myLooper() == handler.looper) return block()
        val result = AtomicReference<Result<T>?>(null)
        val done = CountDownLatch(1)
        handler.post {
            result.set(runCatching(block))
            done.countDown()
        }
        if (!done.await(timeoutMs, TimeUnit.MILLISECONDS)) return null
        return result.get()?.getOrThrow()
    }
}

/** [MessagePort] over `MessageClient` (30 s, as in S5). */
class WearableMessagePort(private val context: Context) : MessagePort {
    override fun send(node: String, path: String, bytes: ByteArray): Boolean = runCatching {
        Tasks.await(Wearable.getMessageClient(context).sendMessage(node, path, bytes), SEND_TIMEOUT_S, TimeUnit.SECONDS)
    }.isSuccess
}

/** [DataPort] over `DataClient.deleteDataItems` (30 s, as in S5). */
class WearableDataPort(private val context: Context) : DataPort {
    override fun delete(uri: String): Boolean = runCatching {
        Tasks.await(Wearable.getDataClient(context).deleteDataItems(uri.toUri()), SEND_TIMEOUT_S, TimeUnit.SECONDS)
    }.isSuccess
}

/** [AssetReader] over `DataClient.getFdForAsset` (60 s, as in S5), bounded at [limit] bytes. */
class WearableAssetReader(private val context: Context) : AssetReader {
    override fun read(asset: Asset, limit: Int): ByteArray {
        val fd = Tasks.await(Wearable.getDataClient(context).getFdForAsset(asset), ASSET_TIMEOUT_S, TimeUnit.SECONDS)
        return fd.inputStream.use { readBounded(it, limit) }
    }
}

/** A [MatchItem] over a Play services [DataItem]; read the fields while the event buffer is open. */
class DataItemMatchItem(item: DataItem, private val reader: AssetReader) : MatchItem {
    override val uri: String = item.uri.toString()
    override val path: String = item.uri.path.orEmpty()
    override val sourceNode: String? = item.uri.host
    private val asset: Asset?
    override val declaredSize: Int?
    override val sha256: String?

    init {
        val map = runCatching { DataMapItem.fromDataItem(item).dataMap }.getOrNull()
        asset = map?.getAsset(PhoneSyncContract.KEY_RECORD)
        declaredSize = if (map != null && map.containsKey(PhoneSyncContract.KEY_SIZE)) map.getInt(PhoneSyncContract.KEY_SIZE) else null
        sha256 = map?.getString(PhoneSyncContract.KEY_SHA256)
    }

    override val hasAsset: Boolean get() = asset != null
    override fun readAsset(limit: Int): ByteArray = reader.read(checkNotNull(asset), limit)
}

/** Reads at most [max] bytes from [input]. */
fun readBounded(input: InputStream, max: Int): ByteArray {
    val out = ByteArrayOutputStream()
    val buf = ByteArray(64 * 1024)
    while (out.size() < max) {
        val n = input.read(buf, 0, minOf(buf.size, max - out.size()))
        if (n < 0) break
        out.write(buf, 0, n)
    }
    return out.toByteArray()
}

private const val SEND_TIMEOUT_S = 30L
private const val ASSET_TIMEOUT_S = 60L
