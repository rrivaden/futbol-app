package futbol.phone.importfit

// Feature: multi-platform-watch-apps, Property 17: Import idempotence
//
// For any sequence of imports of activities drawn from a small set of fitActivityIds, the store
// holds exactly one Match per fitActivityId, with the content of the last import and the id of
// the first. Each sequence mixes imports (random valid Garmin_App FitActivity values whose
// file_id is one of 2 to 4 fixed ids, so the same fitActivityId comes back with new content),
// synced records with a Health Connect state, deletions of an import (the next import of that
// id then gets a new id), re-imports whose atomic write fails (the old Match stays), and store
// reopenings over the same in-memory file system (no cached state).
//
// The import step follows design "Garmin FIT import" steps 4 to 6 over the real MatchStore and
// the Core FitImportMapper and MatchRecordValidator: existing id by findByFitActivityId, map with
// that id, validate the encoded record, then one atomic put. (FitImporter, task 6.32, is not in
// :phone yet; when it lands, its map-validate-store step should replace importOnce below.)
// **Validates: Requirement 21.5**

import futbol.core.fit.FitActivity
import futbol.core.fit.FitActivity.DevKey
import futbol.core.fit.FitImportMapper
import futbol.core.fit.FitLap
import futbol.core.fit.FitRecord
import futbol.core.fit.FitSession
import futbol.core.record.MatchRecordCodec
import futbol.core.record.MatchRecordValidator
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import futbol.phone.health.HealthMapper
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import java.io.IOException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class ImportIdempotencePropertyTest {
    private companion object {
        const val SEED_BASE = 117000
        const val ITERATIONS = 120
        const val DEV = 0
        const val T0 = 1_100_000_000L
        val SYNCED_FIXTURES = listOf("valid-regulation", "valid-score-off", "valid-lost", "valid-knockout-et-shootout")
    }

    /** The core test Prng (android/core testfakes), same LCG, so seeds mean the same thing. */
    private class Prng(seed: Int) {
        private var s: Long = seed.toLong() and 0x7FFFFFFFL
        fun next(): Int { s = (s * 1103515245L + 12345L) % 2147483648L; return s.toInt() }
        fun intIn(lo: Int, hi: Int): Int = lo + next() % (hi - lo + 1)
        fun bool(): Boolean = next() % 2 == 0
        /** In [0, n - 1] from the high bits: the LCG's low bits cycle, so branch choices use these. */
        fun choose(n: Int): Int = (next() shr 16) % n
    }

    private fun dev(vararg p: Pair<Int, Long>): Map<DevKey, Long> = p.associate { DevKey(DEV, it.first) to it.second }

    private val fields = listOf(
        FitActivity.FieldDescription(DEV, 0, "period"), FitActivity.FieldDescription(DEV, 1, "stoppage_time"),
        FitActivity.FieldDescription(DEV, 2, "half_length"), FitActivity.FieldDescription(DEV, 3, "num_periods"),
        FitActivity.FieldDescription(DEV, 4, "position"), FitActivity.FieldDescription(DEV, 10, "playing_time"),
    )

    /** A random valid Garmin_App activity with [fileId] (so its fitActivityId is fixed). */
    private fun activity(rng: Prng, fileId: FitActivity.FileId): FitActivity {
        val start = T0 + rng.intIn(0, 1_000_000)
        val halfLen = rng.intIn(1, 60)
        val laps = ArrayList<FitLap>()
        var t = start
        for (p in 1..2 + rng.choose(2)) {
            if (p > 1) t += rng.intIn(0, 120).toLong()
            val playing = rng.intIn(20, 120)
            val sideline = rng.intIn(0, 20)
            laps += FitLap(t, (playing + sideline).toDouble(),
                dev(0 to p.toLong(), 1 to rng.intIn(0, 20).toLong(), 10 to playing.toLong(), 11 to sideline.toLong()))
            t += playing + sideline
        }
        val sDev = HashMap(dev(2 to halfLen.toLong(), 3 to 2L, 4 to rng.intIn(0, 4).toLong()))
        if (rng.choose(2) == 0) sDev.putAll(dev(5 to rng.intIn(0, 9).toLong(), 6 to rng.intIn(0, 9).toLong()))
        var dist = 0.0
        val records = (start..t step 2).map { s ->
            dist += rng.intIn(0, 80) / 10.0
            FitRecord(s, 614_000_000 + rng.intIn(0, 3000), -1_200_000 + rng.intIn(0, 3000), dist,
                rng.intIn(80, 190), rng.intIn(0, 70) / 10.0, rng.intIn(1, 30).toDouble())
        }
        val session = FitSession(start, (t - start + rng.intIn(0, 30)).toDouble(), dist, 140, 190, 7.0,
            rng.intIn(100, 900).toDouble(), sDev)
        return FitActivity(fileId, listOf(session), laps, records,
            listOf(FitActivity.DevDataId(DEV, FitImportMapper.GARMIN_APP_ID, rng.intIn(1, 30).toLong())), fields)
    }

    private fun fitIdOf(f: FitActivity.FileId) = "${f.manufacturer}-${f.product}-${f.serialNumber}-${f.timeCreated}"

    private var idCounter = 0
    private fun newId() = "00000000-0000-4000-8000-%012d".format(++idCounter)

    /** Design steps 4 to 6: existing id, map, validate, atomic store. Returns the stored bytes. */
    private fun importOnce(store: MatchStore, a: FitActivity, where: String): Pair<String, ByteArray> {
        val existing = store.findByFitActivityId(fitIdOf(a.fileId))
        val mapped = FitImportMapper.map(a, existing) { newId() }
        if (mapped !is FitImportMapper.Result.Mapped) throw AssertionError("$where map gave $mapped")
        val bytes = MatchRecordCodec.encode(mapped.record)
        val v = MatchRecordValidator.validateBytes(bytes)
        assertTrue("$where validator $v", v is MatchRecordValidator.Result.Valid)
        store.put(mapped.record.id, bytes)
        return mapped.record.id to bytes
    }

    private class Synced(val bytes: ByteArray, val health: String)

    @Test
    fun reimportReplacesKeepsFirstIdAndTouchesNothingElse() {
        var reimports = 0
        var failedWrites = 0
        var reopens = 0
        var deletes = 0
        val syncedSource = SYNCED_FIXTURES.map {
            (MatchRecordCodec.decode(Fixtures.matchRecord(it)) as MatchRecordCodec.Decoded.Ok).record
        }
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val io = MemoryStoreIo()
            val log = TestLogger()
            var store = MatchStore(io, log)
            val fileIds = (0 until 2 + rng.choose(3)).map { k ->
                FitActivity.FileId(FitImportMapper.FILE_TYPE_ACTIVITY, 1, 4024L + k % 2, 3_000_000_000L + rng.intIn(0, 9) * 10L + k, T0 + k)
            }
            // Model: fitActivityId -> (id of the first import since the last delete, last import's bytes).
            val imports = LinkedHashMap<String, Pair<String, ByteArray>>()
            val synced = LinkedHashMap<String, Synced>()
            val steps = rng.intIn(6, 16)
            for (step in 0 until steps) {
                val where = "seed=$seed step=$step"
                when (rng.choose(10)) {
                    in 0..5 -> { // import, often of an id already stored
                        val fid = fileIds[rng.choose(fileIds.size)]
                        val key = fitIdOf(fid)
                        val before = imports[key]
                        val fails = before != null && rng.choose(6) == 0
                        if (fails) {
                            io.failWrites = true
                            try { importOnce(store, activity(rng, fid), where); fail("$where write should fail") } catch (_: IOException) { }
                            io.failWrites = false
                            failedWrites++
                        } else {
                            val (id, bytes) = importOnce(store, activity(rng, fid), where)
                            if (before != null) {
                                assertEquals("$where re-import keeps the first id", before.first, id)
                                reimports++
                            } else {
                                assertTrue("$where new import id is new", id !in synced && imports.values.none { it.first == id })
                            }
                            imports[key] = id to bytes
                        }
                    }
                    6, 7 -> { // a synced record arrives, with a Health Connect state
                        val id = newId()
                        val r = syncedSource[rng.choose(syncedSource.size)].copy(id = id)
                        val bytes = MatchRecordCodec.encode(r)
                        val health = if (rng.choose(2) == 0) HealthState.WRITTEN else HealthState.PENDING_NEW
                        store.put(id, bytes)
                        store.setHealthState(id, health)
                        synced[id] = Synced(bytes, health)
                    }
                    8 -> { // delete one import; its next import gets a new id
                        val key = imports.keys.toList().takeIf { it.isNotEmpty() }?.let { it[rng.choose(it.size)] }
                        if (key != null) {
                            assertTrue(where, store.delete(imports.remove(key)!!.first))
                            deletes++
                        }
                    }
                    else -> { store = MatchStore(io, log); reopens++ } // reopen: no cached importRefs
                }
                check(store, io, log, imports, synced, where)
            }
            // Reopened store answers the same.
            check(MatchStore(io, log), io, log, imports, synced, "seed=$seed final-reopen")
        }
        assertTrue("coverage reimports=$reimports failed=$failedWrites reopens=$reopens deletes=$deletes",
            reimports > 100 && failedWrites > 10 && reopens > 20 && deletes > 20)
    }

    private fun check(
        store: MatchStore,
        io: MemoryStoreIo,
        log: TestLogger,
        imports: Map<String, Pair<String, ByteArray>>,
        synced: Map<String, Synced>,
        where: String,
    ) {
        val records = store.records()
        // Store listing: exactly the model's ids, sorted; nothing else and no leftover temp file.
        val want = (imports.values.map { it.first } + synced.keys).sorted()
        assertEquals("$where listing", want, store.listIds())
        assertEquals("$where records", want, records.map { it.id })
        assertTrue("$where no tmp", io.files.keys.none { it.endsWith(MatchStore.TMP_SUFFIX) })
        assertEquals("$where file count", imports.size + 2 * synced.size, io.files.size)
        for ((fitId, v) in imports) {
            val (id, bytes) = v
            // Exactly one Match per fitActivityId, with the id of the first import.
            assertEquals("$where one Match for $fitId", listOf(id), records.filter { it.importRef?.fitActivityId == fitId }.map { it.id })
            assertEquals("$where find $fitId", id, store.findByFitActivityId(fitId))
            // Content of the last import, byte for byte.
            assertArrayEquals("$where content of last import $fitId", bytes, store.getBytes(id))
            // Never a Health Connect state or write for an import.
            assertNull("$where no health file for import", store.healthState(id))
            assertTrue("$where health skips import", !HealthMapper.shouldWrite(assertNotNullRet(store.get(id), where)))
        }
        for ((id, s) in synced) {
            assertArrayEquals("$where synced untouched", s.bytes, store.getBytes(id))
            assertEquals("$where synced health untouched", s.health, store.healthState(id))
        }
        assertTrue("$where no skipped files ${log.lines}", log.lines.none { it.startsWith("W/MatchStore") })
    }

    private fun <T> assertNotNullRet(x: T?, where: String): T { assertNotNull(where, x); return x!! }
}
