package futbol.phone.fit

import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import futbol.core.Logger
import futbol.core.fit.FitImportMapper
import futbol.core.record.MatchRecordCodec
import futbol.phone.store.MatchStore
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.InputStream

/** Where the picked file comes from; [size] is the declared size or null when unknown. */
interface FitSource {
    fun size(): Long?
    fun open(): InputStream?
}

/** A `content://` (or `file://`) document from `ACTION_OPEN_DOCUMENT`; no persisted permission. */
class UriFitSource(private val resolver: ContentResolver, private val uri: Uri) : FitSource {
    override fun size(): Long? = runCatching {
        resolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c ->
            val i = c.getColumnIndex(OpenableColumns.SIZE)
            if (i >= 0 && c.moveToFirst() && !c.isNull(i)) c.getLong(i) else null
        }
    }.getOrNull()?.takeIf { it >= 0 }

    override fun open(): InputStream? = resolver.openInputStream(uri)
}

/**
 * FIT_Import (plan D11, design "Garmin FIT import", Requirements 21.1 to 21.6). Size check and
 * bounded read and decode on [io]; mapping, validation and the store write on [main]. A Match
 * with the same `fitActivityId` is replaced in place (same id, one atomic write). Imports are
 * never queued for Health Connect: the importer has no Health dependency at all.
 */
class FitImporter(
    private val store: MatchStore,
    private val log: Logger,
    private val limitBytes: Int = LIMIT_BYTES,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val main: CoroutineDispatcher = Dispatchers.Main.immediate,
) {
    suspend fun import(source: FitSource): ImportResult {
        val decoded = withContext(io) { readAndDecode(source) }
        val activity = when (decoded) {
            is FitDecoder.Decoded.Failed -> return fail(decoded.reason)
            is FitDecoder.Decoded.Ok -> decoded.activity
        }
        return withContext(main) { mapAndStore(activity) }
    }

    private fun readAndDecode(source: FitSource): FitDecoder.Decoded {
        val declared = runCatching { source.size() }.getOrNull()
        if (declared != null && declared > limitBytes) return FitDecoder.Decoded.Failed("too_large")
        val stream = try {
            source.open()
        } catch (e: Exception) {
            return FitDecoder.Decoded.Failed(e.javaClass.simpleName)
        } ?: return FitDecoder.Decoded.Failed("open")
        val bytes = try {
            stream.use { readBounded(it, limitBytes) }
        } catch (e: Exception) {
            return FitDecoder.Decoded.Failed(e.javaClass.simpleName)
        } ?: return FitDecoder.Decoded.Failed("too_large")
        return FitDecoder.decode(bytes)
    }

    private fun mapAndStore(activity: futbol.core.fit.FitActivity): ImportResult {
        val first = FitImportMapper.map(activity, null)
        val mapped = when (first) {
            FitImportMapper.Result.NotFutbol -> return ImportResult.NotFutbol
            is FitImportMapper.Result.Failed -> return fail("map:" + first.reason)
            is FitImportMapper.Result.Mapped -> first
        }
        val fitId = mapped.record.importRef?.fitActivityId ?: return fail("map:import")
        val existing = store.findByFitActivityId(fitId)
        val record = if (existing == null) mapped.record else {
            when (val again = FitImportMapper.map(activity, existing)) {
                is FitImportMapper.Result.Mapped -> again.record
                else -> return fail("map:again")
            }
        }
        val bytes = MatchRecordCodec.encode(record)
        when (val v = MatchRecordCodec.decode(bytes)) {
            is MatchRecordCodec.Decoded.Rejected -> return fail("rule:" + v.rule)
            is MatchRecordCodec.Decoded.Ok -> Unit
        }
        try {
            store.put(record.id, bytes)
        } catch (e: Exception) {
            return fail(e.javaClass.simpleName)
        }
        log.i(TAG, "imported ${record.id.take(8)} ${bytes.size} B" + if (existing != null) " (replaced)" else "")
        return ImportResult.Imported(record.id, replaced = existing != null)
    }

    private fun fail(reason: String): ImportResult {
        log.w(TAG, "import failed: $reason")
        return ImportResult.Failed(reason)
    }

    companion object {
        const val LIMIT_BYTES = 8 * 1024 * 1024
        private const val TAG = "FitImport"

        /** Reads at most [limit] + 1 bytes; null when the stream is longer than [limit]. */
        fun readBounded(input: InputStream, limit: Int): ByteArray? {
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            var total = 0L
            while (true) {
                val want = minOf(buf.size.toLong(), limit + 1L - total).toInt()
                if (want <= 0) break
                val n = input.read(buf, 0, want)
                if (n < 0) break
                out.write(buf, 0, n)
                total += n
            }
            return if (total > limit) null else out.toByteArray()
        }
    }
}
