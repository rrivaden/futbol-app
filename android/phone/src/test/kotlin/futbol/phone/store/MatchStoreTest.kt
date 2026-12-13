package futbol.phone.store
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import java.io.File
import java.io.IOException
import java.nio.file.Files
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
// Task 6.1, plan D2: the companion MatchStore over the in-memory StoreIo and over real files.
class MatchStoreTest {
    private val regulation = Fixtures.matchRecord("valid-regulation")
    private val regulationId = "5e1d0c4a-0000-4000-8000-000000000001"
    private val imported = Fixtures.matchRecord("valid-imported-fit")
    private val importedId = "5e1d0c4a-0000-4000-8000-000000000005"
    private val lost = Fixtures.matchRecord("valid-lost")
    private val lostId = "5e1d0c4a-0000-4000-8000-000000000004"
    private val log = TestLogger()
    @Test
    fun putGetHasListDelete() {
        val io = MemoryStoreIo()
        val s = MatchStore(io, log)
        assertFalse(s.has(regulationId))
        s.put(regulationId, regulation)
        s.put(lostId, lost)
        assertTrue(s.has(regulationId))
        assertArrayEquals(regulation, s.getBytes(regulationId))
        assertEquals(regulationId, s.get(regulationId)?.id)
        assertEquals(listOf(regulationId, lostId).sorted(), s.listIds())
        s.setHealthState(regulationId, HealthState.WRITTEN)
        assertTrue(s.delete(regulationId))
        assertFalse(s.has(regulationId))
        assertNull(s.healthState(regulationId))
        assertEquals(setOf("$lostId.json"), io.files.keys)
        assertFalse(s.delete(regulationId))
    }
    @Test
    fun secondPutReplacesAndChangesCount() {
        val s = MatchStore(MemoryStoreIo(), log)
        val before = s.changes.value
        s.put(regulationId, regulation)
        s.put(regulationId, lost) // raw bytes: the store does not validate on put
        assertArrayEquals(lost, s.getBytes(regulationId))
        assertEquals(before + 2, s.changes.value)
    }
    @Test
    fun badIdsAreRejectedBeforeAnyPath() {
        val io = MemoryStoreIo()
        val s = MatchStore(io, log)
        for (bad in listOf("../x", "5E1D0C4A-0000-4000-8000-000000000001", "", "5e1d0c4a-0000-4000-8000-00000000001", "a/b")) {
            assertThrows(IllegalArgumentException::class.java) { s.put(bad, regulation) }
            assertThrows(IllegalArgumentException::class.java) { s.setHealthState(bad, HealthState.WRITTEN) }
            assertFalse(s.has(bad))
            assertNull(s.get(bad))
            assertNull(s.healthState(bad))
            assertFalse(s.delete(bad))
        }
        assertTrue(io.files.isEmpty())
    }
    @Test
    fun corruptOrMismatchedFilesAreSkippedWithTheRuleOnly() {
        val io = MemoryStoreIo()
        io.files["$regulationId.json"] = regulation
        io.files["$lostId.json"] = "{ not json".toByteArray()
        io.files["$importedId.json"] = regulation // id inside differs from the file name
        val s = MatchStore(io, log)
        assertEquals(listOf(regulationId), s.listIds())
        assertEquals(2, log.lines.count { it.startsWith("W/") }) // one per skipped file
        assertNull(s.get(lostId))
        val warns = log.lines.filter { it.startsWith("W/") }
        assertTrue(warns.any { it.contains("id mismatch") })
        // Logs carry the id's first 8 chars only, never record content.
        assertTrue(warns.none { it.contains(lostId) || it.contains("not json") })
    }
    @Test
    fun leftoverTmpFilesAreDeletedOnOpen() {
        val io = MemoryStoreIo()
        io.files["$regulationId.json"] = regulation
        io.files["$lostId.json.tmp"] = lost
        io.files["$regulationId.health.tmp"] = "written".toByteArray()
        MatchStore(io, log)
        assertEquals(setOf("$regulationId.json"), io.files.keys)
    }
    @Test
    fun findByFitActivityId() {
        val s = MatchStore(MemoryStoreIo(), log)
        s.put(regulationId, regulation)
        assertNull(s.findByFitActivityId("1-4315-3400000001-1112194800"))
        s.put(importedId, imported)
        assertEquals(importedId, s.findByFitActivityId("1-4315-3400000001-1112194800"))
        assertNull(s.findByFitActivityId("other"))
        s.delete(importedId)
        assertNull(s.findByFitActivityId("1-4315-3400000001-1112194800"))
    }
    @Test
    fun healthStateReadWriteAndMissing() {
        val io = MemoryStoreIo()
        val s = MatchStore(io, log)
        s.put(regulationId, regulation)
        assertNull(s.healthState(regulationId))
        s.setHealthState(regulationId, HealthState.PENDING_NEW)
        assertEquals("pending:new", s.healthState(regulationId))
        assertTrue(HealthState.isPending(s.healthState(regulationId)))
        s.setHealthState(regulationId, "pending:error:IOException")
        assertEquals("pending:error:IOException", s.healthState(regulationId))
        s.setHealthState(regulationId, HealthState.WRITTEN)
        assertEquals("written", s.healthState(regulationId))
        assertFalse(HealthState.isPending(s.healthState(regulationId)))
        for (bad in listOf("", "pending:", "pending:a\nb", "done", "pending:" + "x".repeat(200))) {
            assertThrows(IllegalArgumentException::class.java) { s.setHealthState(regulationId, bad) }
        }
    }
    @Test
    fun failedWriteThrowsAndKeepsTheOldRecord() {
        val io = MemoryStoreIo()
        val s = MatchStore(io, log)
        s.put(regulationId, regulation)
        io.failWrites = true
        assertThrows(IOException::class.java) { s.put(regulationId, lost) }
        assertThrows(IOException::class.java) { s.setHealthState(regulationId, HealthState.PENDING_NEW) }
        assertArrayEquals(regulation, s.getBytes(regulationId))
        assertNull(s.healthState(regulationId))
    }
    @Test
    fun fileStoreIoWritesAtomicallyAndReplaces() {
        val dir = Files.createTempDirectory("matchstore").toFile()
        try {
            val matches = File(dir, MatchStore.DIR) // created on first write
            val s = MatchStore(FileStoreIo(matches), log)
            s.put(regulationId, lost)
            s.put(regulationId, regulation) // same id again: replaced, not appended
            s.setHealthState(regulationId, HealthState.PENDING_NEW)
            s.setHealthState(regulationId, HealthState.WRITTEN)
            assertEquals(setOf("$regulationId.json", "$regulationId.health"), matches.list()!!.toSet())
            assertArrayEquals(regulation, File(matches, "$regulationId.json").readBytes())
            assertEquals("written\n", File(matches, "$regulationId.health").readText())
            // A crash between the temp write and the move leaves a .tmp; the next open removes it.
            File(matches, "$lostId.json.tmp").writeBytes(lost)
            val reopened = MatchStore(FileStoreIo(matches), log)
            assertFalse(File(matches, "$lostId.json.tmp").exists())
            assertEquals(listOf(regulationId), reopened.listIds())
            assertEquals("written", reopened.healthState(regulationId))
        } finally {
            dir.deleteRecursively()
        }
    }
}
