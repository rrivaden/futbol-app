package futbol.wear.journal

import futbol.core.MetricsSnapshot
import futbol.core.PeriodStats
import futbol.core.PeriodStatsAccumulator
import futbol.core.journal.JournalEntry
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import kotlin.random.Random

/** Task 5.9: `journal.jsonl` line codec (design "Match_Journal and recovery", Entries). */
class JournalCodecTest {
    private val kickoff = JournalEntry(
        t = 1_000L, op = "button",
        m = MetricsSnapshot(elapsedTimeMs = 0L, distanceM = 0.0, hr = 80),
        settings = JsonObject(mapOf("halfLen" to JsonPrimitive(45), "knockout" to JsonPrimitive(true), "maxHr" to JsonNull)),
        epochMs = 1_765_500_000_000L,
    )
    private val halfEnd = JournalEntry(
        t = 2_701_000L, op = "endHalfConfirmed",
        m = MetricsSnapshot(elapsedTimeMs = 2_700_000L, distanceM = 4321.5, hr = 150, speedMps = 3.25, calories = 300),
        stats = PeriodStats(1, 2_700_000L, 60_000L, 2_500_000L, 200_000L, 4321.5, 151, 182, 7.5),
        samples = PeriodStatsAccumulator.Samples(hrSum = 377_500L, hrCount = 2500, maxHr = 183, maxSpeedMps = 7.75),
    )

    @Test
    fun entriesRoundTripIncludingStatsSamples() {
        val goal = JournalEntry(t = 5_000L, op = "goal", args = JsonObject(mapOf("home" to JsonPrimitive(true))))
        val lost = JournalEntry(t = 9_000L, op = "recorderLost", args = JsonObject(mapOf("elapsedMs" to JsonPrimitive(8_000_000_000L))))
        for (e in listOf(kickoff, halfEnd, goal, lost)) {
            val line = JournalCodec.encode(e)
            assertFalse(line.contains('\n'))
            assertEquals(e, JournalCodec.decode(line))
        }
        val line = JournalCodec.encode(halfEnd)
        assertTrue(line, line.contains("\"stats\":{") && line.contains("\"samples\":{\"hrSum\":377500"))
        assertTrue(line.contains("\"do\":\"endHalfConfirmed\""))
    }

    @Test
    fun statsWithoutSamplesStillDecodes() {
        val e = halfEnd.copy(samples = null)
        val d = JournalCodec.decode(JournalCodec.encode(e))
        assertEquals(e, d)
        assertEquals(null, d.samples)
    }

    @Test
    fun gpsQualityAndSensorFlagAreNotJournaledAndNonFiniteIsAbsent() {
        val e = JournalEntry(t = 1L, op = "lock", args = JsonObject(mapOf("on" to JsonPrimitive(true))),
            m = MetricsSnapshot(speedMps = Double.NaN, gps = futbol.core.GpsQuality.OK, hrSensorOk = true))
        val d = JournalCodec.decode(JournalCodec.encode(e))
        assertEquals(MetricsSnapshot(), d.m)
    }

    @Test
    fun malformedLinesThrow() {
        val bad = listOf(
            "", "{", "[]", "{\"t\":1}", "{\"do\":\"button\"}",
            "{\"t\":1,\"do\":\"nope\"}",
            "{\"t\":1,\"do\":\"button\",\"extra\":1}",
            "{\"t\":\"1\",\"do\":\"button\"}",
            "{\"t\":1,\"do\":\"button\",\"m\":{\"hr\":\"x\"}}",
            "{\"t\":1,\"do\":\"button\",\"m\":{\"gps\":\"OK\"}}",
            "{\"t\":1,\"do\":\"endHalfConfirmed\",\"stats\":{\"durationMs\":1}}",
            "{\"t\":1,\"do\":\"endHalfConfirmed\",\"stats\":{\"period\":1,\"samples\":{\"hrCount\":1}}}",
            "{\"t\":1,\"do\":\"goal\",\"args\":{\"who\":true}}",
            "{\"t\":1,\"do\":\"button\",\"settings\":{\"colour\":1}}",
            "{\"t\":1,\"do\":\"button\",\"epochMs\":1.5}",
        )
        for (l in bad) {
            try {
                JournalCodec.decode(l)
                fail("decoded: $l")
            } catch (_: JournalCodecException) {
            }
        }
    }

    /** Property: random entries survive encode → decode. **Validates: Requirements 4.4, 4.5** */
    @Test
    fun randomEntriesRoundTrip() {
        val r = Random(0x5A9)
        fun <T> maybe(v: () -> T): T? = if (r.nextBoolean()) v() else null
        repeat(300) {
            val withStats = r.nextInt(4) == 0
            val e = JournalEntry(
                t = r.nextLong(0, Long.MAX_VALUE / 2),
                op = JournalCodec.JOURNAL_DO.random(r),
                args = if (r.nextBoolean()) JournalEntry.EMPTY_ARGS else JsonObject(mapOf("home" to JsonPrimitive(r.nextBoolean()))),
                m = maybe { MetricsSnapshot(maybe { r.nextLong(0, 1L shl 40) }, maybe { r.nextLong(0, 1L shl 40) }, maybe { r.nextDouble(0.0, 2e4) },
                    maybe { r.nextInt(30, 220) }, maybe { r.nextInt(30, 220) }, maybe { r.nextInt(30, 220) }, maybe { r.nextDouble(0.0, 12.0) },
                    maybe { r.nextDouble(0.0, 12.0) }, maybe { r.nextInt(0, 3000) }) },
                stats = if (withStats) PeriodStats(r.nextInt(1, 5), r.nextLong(0, 1L shl 32), r.nextLong(0, 1L shl 20), r.nextLong(0, 1L shl 32),
                    r.nextLong(0, 1L shl 32), maybe { r.nextDouble(0.0, 2e4) }, maybe { r.nextInt(30, 220) }, maybe { r.nextInt(30, 220) },
                    maybe { r.nextDouble(0.0, 12.0) }) else null,
                samples = if (withStats) maybe { PeriodStatsAccumulator.Samples(r.nextLong(0, 1L shl 40), r.nextInt(0, 1 shl 20),
                    maybe { r.nextInt(30, 220) }, maybe { r.nextDouble(0.0, 12.0) }) } else null,
                epochMs = maybe { r.nextLong(0, 1L shl 42) },
            )
            assertEquals(e, JournalCodec.decode(JournalCodec.encode(e)))
        }
    }
}
