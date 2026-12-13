package futbol.phone.fit

import futbol.core.fit.FitActivity.DevKey
import futbol.core.record.MatchRecord
import futbol.phone.TestLogger
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Task 6.32: decoder spike, size limit, replace by `fitActivityId`, no Health queue, toasts. */
class FitImporterTest {
    private val log = TestLogger()
    private val io = MemoryStoreIo()
    private val store = MatchStore(io, log)
    private fun importer(limit: Int = FitImporter.LIMIT_BYTES) =
        FitImporter(store, log, limit, Dispatchers.Unconfined, Dispatchers.Unconfined)
    private fun run(src: FitSource, limit: Int = FitImporter.LIMIT_BYTES) = runBlocking { importer(limit).import(src) }

    /** The developer-field spike (plan risk 1): the Java SDK hands back every (devIndex, field) value. */
    @Test fun decoderRoundTripsDeveloperFields() {
        val a = FitTestFiles.regulation()
        val d = FitDecoder.decode(FitTestFiles.encode(a)) as FitDecoder.Decoded.Ok
        println("session dev keys: " + d.activity.sessions.single().dev.keys.sortedBy { it.fieldNumber })
        assertEquals(45L, d.activity.sessions.single().dev[DevKey(0, 2)])
        assertEquals(listOf(1L, 2L), d.activity.laps.map { it.dev[DevKey(0, 0)] })
        assertEquals(a, d.activity)
    }

    @Test fun importsAndNeverQueuesHealthConnect() {
        val r = run(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation())))
        r as ImportResult.Imported
        assertFalse(r.replaced)
        val m = store.get(r.id)!!
        assertEquals(MatchRecord.APP_GARMIN, m.app)
        assertEquals("1-4024-3456789012-${FitTestFiles.T0 - 5}", m.importRef!!.fitActivityId)
        assertNull(store.healthState(r.id))
        assertEquals(listOf(r.id + MatchStore.JSON), io.list())
        assertNull(r.toastText())
    }

    @Test fun reimportReplacesSameIdAtomically() {
        val first = run(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation(2, 1)))) as ImportResult.Imported
        val again = run(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation(3, 1)))) as ImportResult.Imported
        assertTrue(again.replaced)
        assertEquals(first.id, again.id)
        assertEquals(3, store.get(first.id)!!.score!!.home)
        assertEquals(listOf(first.id + MatchStore.JSON), io.list())
        // A different FIT activity (another serial number) is a new Match.
        val other = run(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation(serial = 7L)))) as ImportResult.Imported
        assertNotEquals(first.id, other.id)
        assertEquals(2, store.records().size)
    }

    @Test fun declaredSizeOverLimitFailsWithoutReading() {
        val src = FitTestFiles.Bytes(ByteArray(10), declared = 1025)
        assertEquals(ImportResult.Failed("too_large"), run(src, limit = 1024))
        assertEquals(0, src.opened)
    }

    @Test fun unknownOrWrongSizeIsStillBounded() {
        val big = FitTestFiles.encode(FitTestFiles.regulation())
        assertTrue(big.size > 1024)
        assertEquals(ImportResult.Failed("too_large"), run(FitTestFiles.Bytes(big, declared = null), limit = 1024))
        assertEquals(ImportResult.Failed("too_large"), run(FitTestFiles.Bytes(big, declared = 100), limit = 1024))
        assertTrue(store.records().isEmpty())
        // Exactly at the limit passes the size step.
        assertTrue(run(FitTestFiles.Bytes(big, declared = null), limit = big.size) is ImportResult.Imported)
    }

    @Test fun readBoundedStopsAtLimitPlusOne() {
        assertEquals(1024, FitImporter.readBounded(ByteArray(1024).inputStream(), 1024)!!.size)
        assertNull(FitImporter.readBounded(ByteArray(1025).inputStream(), 1024))
    }

    @Test fun toasts() {
        assertEquals("Import failed", ImportResult.Failed("x").toastText())
        assertEquals("Not a Futbol activity", ImportResult.NotFutbol.toastText())
    }

    @Test fun logsCarryNoRecordContent() {
        run(FitTestFiles.Bytes(FitTestFiles.encode(FitTestFiles.regulation())))
        run(FitTestFiles.Bytes(ByteArray(10), declared = 1025), limit = 1024)
        assertTrue(log.lines.toString(), log.lines.none { it.contains("614") || it.contains("2-1") })
    }
}
