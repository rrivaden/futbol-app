package futbol.wear.journal

import futbol.core.record.HrSample
import futbol.core.record.RoutePoint
import futbol.wear.platform.MainThread
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.random.Random

/** Task 5.9: `samples.bin` 36-byte records (design "Match_Journal and recovery", Samples). */
class SampleLogTest {
    @get:Rule val tmp = TemporaryFolder()
    private val log = FileJournalTest.ListLog()
    private var now = 0L
    private fun sampleLog() = SampleLog(tmp.root, log) { now }

    @Before fun off() { MainThread.enabled = false }
    @After fun on() { MainThread.enabled = true }

    @Test
    fun routeRecordByteLayout() {
        val b = SampleLog.encodeRoute(RoutePoint(0x0102030405060708L, 40.5, -3.25, 4.5, null))
        assertEquals(36, b.size)
        val le = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(1.toByte(), b[0])
        assertArrayEquals(byteArrayOf(0, 0, 0), b.copyOfRange(1, 4))
        assertArrayEquals(byteArrayOf(8, 7, 6, 5, 4, 3, 2, 1), b.copyOfRange(4, 12)) // little-endian Int64
        assertEquals(40.5, le.getDouble(12), 0.0)
        assertEquals(-3.25, le.getDouble(20), 0.0)
        assertEquals(4.5f, le.getFloat(28), 0f)
        assertTrue(le.getFloat(32).isNaN()) // null speed
    }

    @Test
    fun hrRecordByteLayout() {
        val b = SampleLog.encodeHr(HrSample(1_765_500_000_123L, 172))
        assertEquals(36, b.size)
        val le = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(2.toByte(), b[0])
        assertEquals(1_765_500_000_123L, le.getLong(4))
        assertEquals(172, le.getInt(12))
        assertTrue(b.copyOfRange(16, 36).all { it == 0.toByte() })
    }

    @Test
    fun bufferedUntilSixtySecondsOrFlushThenReadBack() {
        val s = sampleLog()
        s.addRoute(RoutePoint(1_000L, 40.0, -3.0, 5.0, 2.5))
        s.addHr(HrSample(1_000L, 120))
        assertFalse(s.file.exists()) // buffered
        assertEquals(1, s.route().size) // reads include the buffer
        now = 60_000L
        s.addHr(HrSample(61_000L, 130)) // 60 s since the first add: flush
        assertEquals(3L * 36, s.file.length())
        s.addRoute(RoutePoint(62_000L, 40.1, -3.1, 6.0, null))
        assertTrue(s.flush()) // state change
        assertEquals(4L * 36, s.file.length())
        val back = sampleLog() // after a restart
        assertEquals(listOf(RoutePoint(1_000L, 40.0, -3.0, 5.0, 2.5), RoutePoint(62_000L, 40.1, -3.1, 6.0, null)), back.route())
        assertEquals(listOf(HrSample(1_000L, 120), HrSample(61_000L, 130)), back.hr())
        assertEquals(listOf(HrSample(61_000L, 130)), back.hr(sinceEpochMs = 2_000L))
    }

    @Test
    fun partialTailIsIgnoredAndCutBeforeTheNextWriteUnknownKindSkipped() {
        val s = sampleLog()
        s.addHr(HrSample(1L, 100)); s.flush()
        s.file.appendBytes(ByteArray(36).also { it[0] = 9 }) // unknown kind
        s.file.appendBytes(SampleLog.encodeHr(HrSample(2L, 101)).copyOf(20)) // died inside a write
        assertEquals(listOf(HrSample(1L, 100)), s.hr())
        assertTrue(log.lines.any { it.startsWith("W partial last record ignored") })
        assertTrue(log.lines.any { it.startsWith("W 1 records of unknown kind") })
        s.addHr(HrSample(3L, 102)); s.flush()
        assertEquals(3L * 36, s.file.length())
        assertEquals(listOf(HrSample(1L, 100), HrSample(3L, 102)), sampleLog().hr())
    }

    @Test
    fun clearDeletesFileAndBuffer() {
        val s = sampleLog()
        s.addHr(HrSample(1L, 100)); s.flush(); s.addHr(HrSample(2L, 101))
        s.clear()
        assertFalse(s.file.exists())
        assertEquals(emptyList<HrSample>(), s.hr())
    }

    /** Property: any route point survives the record (Float32 accuracy/speed, NaN ↔ null). **Validates: Requirement 4.5** */
    @Test
    fun randomRoutePointsRoundTrip() {
        val r = Random(36)
        repeat(500) {
            val p = RoutePoint(r.nextLong(), r.nextDouble(-90.0, 90.0), r.nextDouble(-180.0, 180.0),
                if (r.nextInt(5) == 0) null else r.nextDouble(0.0, 50.0), if (r.nextBoolean()) null else r.nextDouble(0.0, 12.0))
            val d = SampleLog.decodeRoute(ByteBuffer.wrap(SampleLog.encodeRoute(p)).order(ByteOrder.LITTLE_ENDIAN))!!
            assertEquals(p.copy(accuracyM = p.accuracyM?.toFloat()?.toDouble(), speedMps = p.speedMps?.toFloat()?.toDouble()), d)
        }
    }
}
