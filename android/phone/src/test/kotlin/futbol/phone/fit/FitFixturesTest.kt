package futbol.phone.fit

import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Task 6.32 (Requirements 21.3, 21.4, 21.7, 21.8): every `shared/fixtures/fit/` file decoded by the
 * real Garmin Java SDK through [FitImporter]. A `.fit` with a `.expected.json` must map to that
 * Match_Record apart from `id`. The three recorded fixtures come from task 6.20 on the Mac; until
 * they are there their tests are skipped (JUnit assumption) with the reason in the report.
 */
class FitFixturesTest {
    private val store = MatchStore(MemoryStoreIo(), TestLogger())
    private fun import(f: File) = runBlocking {
        FitImporter(store, TestLogger(), io = Dispatchers.Unconfined, main = Dispatchers.Unconfined)
            .import(FitTestFiles.Bytes(f.readBytes()))
    }

    private fun recorded(name: String) {
        val fit = File(Fixtures.fitDir, "$name.fit")
        val expected = File(Fixtures.fitDir, "$name.expected.json")
        assumeTrue("$name.fit / $name.expected.json not recorded yet (task 6.20, Mac Mailbox upload-fit)", fit.isFile && expected.isFile)
        val r = import(fit)
        assertTrue("$name: $r", r is ImportResult.Imported)
        val actual = store.get((r as ImportResult.Imported).id)!!
        assertEquals(expectedRecord(expected, actual.id), actual)
    }

    /** The expected file has no `id`; the actual id is inserted so the codec validates it too. */
    private fun expectedRecord(f: File, id: String): futbol.core.record.MatchRecord {
        val text = f.readText().trim()
        require(text.startsWith("{")) { "${f.name}: not a JSON object" }
        val withId = "{\"id\":\"$id\"," + text.substring(1)
        val d = MatchRecordCodec.decode(withId.toByteArray())
        assertTrue("${f.name}: $d", d is MatchRecordCodec.Decoded.Ok)
        return (d as MatchRecordCodec.Decoded.Ok).record
    }

    @Test fun regulationScore() = recorded("regulation-score")
    @Test fun scoreOff() = recorded("score-off")
    @Test fun knockoutEtShootout() = recorded("knockout-et-shootout")

    @Test fun notFutbol() = assertEquals(ImportResult.NotFutbol, import(File(Fixtures.fitDir, "not-futbol.fit")))

    @Test fun corruptCrc() {
        val r = import(File(Fixtures.fitDir, "corrupt-crc.fit"))
        assertEquals(ImportResult.Failed("integrity"), r)
        assertEquals("Import failed", r.toastText())
    }

    @Test fun truncated() {
        val r = import(File(Fixtures.fitDir, "truncated.fit"))
        assertTrue("$r", r is ImportResult.Failed)
        assertEquals("Import failed", r.toastText())
    }

    /** Every `.fit` in the folder is covered: a known negative or one with an expected record. */
    @Test fun everyFixtureIsCovered() {
        val negatives = setOf("not-futbol.fit", "corrupt-crc.fit", "truncated.fit")
        val files = Fixtures.fitFiles().map { it.name }
        assertTrue(files.containsAll(negatives))
        val loose = files.filter { it !in negatives && !File(Fixtures.fitDir, it.removeSuffix(".fit") + ".expected.json").isFile }
        assertEquals("fixtures without .expected.json", emptyList<String>(), loose)
        // Any other recorded fixture added later is compared too, not only the three named above.
        for (name in files.filter { it !in negatives }) recorded(name.removeSuffix(".fit"))
    }
}
