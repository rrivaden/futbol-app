package futbol.wear.journal

import futbol.core.Logger
import futbol.core.record.HrSample
import futbol.core.record.RoutePoint
import futbol.wear.platform.MainThread
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Route points and HR samples of the Match in progress, in `samples.bin` (design "Match_Journal
 * and recovery", Samples). Fixed 36-byte little-endian records:
 *
 * | offset | size | route point ([KIND_ROUTE])      | HR sample ([KIND_HR]) |
 * |--------|------|---------------------------------|-----------------------|
 * | 0      | 1    | kind                            | kind                  |
 * | 1      | 3    | zero padding                    | zero padding          |
 * | 4      | 8    | `Int64` epoch ms                | `Int64` epoch ms      |
 * | 12     | 8    | `Float64` lat                   | `Int32` bpm (4 bytes) |
 * | 20     | 8    | `Float64` lon                   | zero padding          |
 * | 28     | 4    | `Float32` accuracy m, NaN = null| zero padding          |
 * | 32     | 4    | `Float32` speed m/s, NaN = null | zero padding          |
 *
 * New samples are buffered in memory and appended (with `FileDescriptor.sync()`) when the last
 * flush is [FLUSH_INTERVAL_MS] old (checked on each add, [nowMs] monotonic), and on [flush],
 * which MatchService calls at each state change. [route]/[hr] read the file plus the buffer, for
 * the record builder and for recovery. A trailing partial record (process died inside a write)
 * is ignored and cut off before the next write; a record with an unknown kind is skipped (W).
 * [clear] runs at kickoff (through `FileJournal.onKickoff`), so the file holds one Match.
 */
class SampleLog(
    dir: File,
    private val log: Logger,
    private val nowMs: () -> Long,
) {
    val file = File(dir, FILE_NAME)
    private val buffer = ArrayList<ByteArray>()
    private var lastFlushMs: Long? = null

    fun addRoute(p: RoutePoint) {
        MainThread.check("SampleLog.addRoute")
        buffer += encodeRoute(p)
        maybeFlush()
    }

    fun addHr(s: HrSample) {
        MainThread.check("SampleLog.addHr")
        buffer += encodeHr(s)
        maybeFlush()
    }

    /** Appends the buffer to the file; false (buffer kept, W) on an I/O failure. */
    fun flush(): Boolean {
        MainThread.check("SampleLog.flush")
        lastFlushMs = nowMs()
        if (buffer.isEmpty()) return true
        val out = ByteArray(buffer.size * RECORD_SIZE)
        buffer.forEachIndexed { i, r -> System.arraycopy(r, 0, out, i * RECORD_SIZE, RECORD_SIZE) }
        return try {
            cutPartialTail()
            FileOutputStream(file, true).use { s ->
                s.write(out)
                s.flush()
                s.fd.sync()
            }
            buffer.clear()
            true
        } catch (e: IOException) {
            log.w(TAG, "flush failed: ${e.javaClass.simpleName}: ${e.message}")
            false
        }
    }

    /** Route points with `epochMs >= sinceEpochMs`, file then buffer order. */
    fun route(sinceEpochMs: Long = Long.MIN_VALUE): List<RoutePoint> =
        records().mapNotNull { decodeRoute(it) }.filter { it.epochMs >= sinceEpochMs }

    /** HR samples with `epochMs >= sinceEpochMs`, file then buffer order. */
    fun hr(sinceEpochMs: Long = Long.MIN_VALUE): List<HrSample> =
        records().mapNotNull { decodeHr(it) }.filter { it.epochMs >= sinceEpochMs }

    fun clear() {
        MainThread.check("SampleLog.clear")
        buffer.clear()
        lastFlushMs = nowMs()
        if (file.exists() && !file.delete()) log.w(TAG, "clear: delete failed")
    }

    private fun maybeFlush() {
        val now = nowMs()
        val last = lastFlushMs ?: now.also { lastFlushMs = it }
        if (now - last >= FLUSH_INTERVAL_MS) flush()
    }

    private fun records(): List<ByteBuffer> {
        val out = ArrayList<ByteBuffer>()
        if (file.exists()) {
            val bytes = try {
                file.readBytes()
            } catch (e: IOException) {
                log.w(TAG, "read failed: ${e.javaClass.simpleName}")
                ByteArray(0)
            }
            val whole = bytes.size / RECORD_SIZE
            if (bytes.size % RECORD_SIZE != 0) log.w(TAG, "partial last record ignored (${bytes.size % RECORD_SIZE} bytes)")
            for (i in 0 until whole) out += le(ByteBuffer.wrap(bytes, i * RECORD_SIZE, RECORD_SIZE).slice())
        }
        for (r in buffer) out += le(ByteBuffer.wrap(r))
        var unknown = 0
        val known = out.filter { b -> (b.get(0).toInt() in KINDS).also { if (!it) unknown++ } }
        if (unknown > 0) log.w(TAG, "$unknown records of unknown kind skipped")
        return known
    }

    private fun cutPartialTail() {
        if (!file.exists()) return
        val len = file.length()
        val rem = len % RECORD_SIZE
        if (rem == 0L) return
        log.w(TAG, "partial last record cut ($rem bytes)")
        RandomAccessFile(file, "rw").use { it.setLength(len - rem) }
    }

    companion object {
        const val FILE_NAME = "samples.bin"
        const val RECORD_SIZE = 36
        const val KIND_ROUTE: Byte = 1
        const val KIND_HR: Byte = 2
        const val FLUSH_INTERVAL_MS = 60_000L
        private val KINDS = setOf(KIND_ROUTE.toInt(), KIND_HR.toInt())
        private const val TAG = "SampleLog"

        private fun le(b: ByteBuffer): ByteBuffer = b.order(ByteOrder.LITTLE_ENDIAN)

        fun encodeRoute(p: RoutePoint): ByteArray {
            val b = le(ByteBuffer.allocate(RECORD_SIZE))
            b.put(0, KIND_ROUTE)
            b.putLong(4, p.epochMs)
            b.putDouble(12, p.lat)
            b.putDouble(20, p.lon)
            b.putFloat(28, p.accuracyM?.toFloat() ?: Float.NaN)
            b.putFloat(32, p.speedMps?.toFloat() ?: Float.NaN)
            return b.array()
        }

        fun encodeHr(s: HrSample): ByteArray {
            val b = le(ByteBuffer.allocate(RECORD_SIZE))
            b.put(0, KIND_HR)
            b.putLong(4, s.epochMs)
            b.putInt(12, s.bpm)
            return b.array()
        }

        internal fun decodeRoute(b: ByteBuffer): RoutePoint? {
            if (b.get(0) != KIND_ROUTE) return null
            fun f(off: Int): Double? = b.getFloat(off).takeUnless { it.isNaN() }?.toDouble()
            return RoutePoint(b.getLong(4), b.getDouble(12), b.getDouble(20), f(28), f(32))
        }

        internal fun decodeHr(b: ByteBuffer): HrSample? {
            if (b.get(0) != KIND_HR) return null
            return HrSample(b.getLong(4), b.getInt(12))
        }
    }
}
