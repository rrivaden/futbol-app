package futbol.core.fit

// Feature: multi-platform-watch-apps, Property 16: FIT mapping validity
//
// For any generated FitActivity with the Garmin_App developer data id and fields, FitImportMapper
// gives a record that passes MatchRecordValidator, has one Period per lap in lap order and the
// facts of the developer fields; for any activity without them it gives the "Not a Futbol
// activity" result. Activities have 2 to 4 laps in time order (with or without a Break between
// them), records at 1 Hz from the first kickoff to the end of the last Period, random developer
// values in range, optional score and knockout fields, and sometimes no fields 10 to 13.
// **Validates: Requirements 21.2, 21.3**
import futbol.core.fit.FitImportMapper.Result
import futbol.core.fit.FitTestSupport.T0
import futbol.core.fit.FitTestSupport.dev
import futbol.core.record.MatchRecordCodec
import futbol.core.record.MatchRecordValidator
import futbol.core.record.RecordShootout
import futbol.core.record.TeamScore
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

class FitMappingPropertyTest {
    private companion object {
        const val SEED_BASE = 103000
        const val ITERATIONS = 150
    }

    private class Gen(val a: FitActivity, val halfLen: Int, val position: Int, val score: Pair<Int, Int>?, val et: Int?, val pens: Pair<Int, Int>?)

    private fun generate(rng: Prng): Gen {
        // First draw: the low bits of later Prng draws are correlated with the earlier branches.
        val modern = (rng.next() shr 16) % 4 != 0
        val halfLen = rng.intIn(1, 60)
        val position = rng.intIn(0, 4)
        val score = if (rng.intIn(0, 3) != 0) rng.intIn(0, 20) to rng.intIn(0, 20) else null
        val knockout = rng.bool()
        val et = if (knockout) rng.intIn(0, halfLen) else null
        val pens = if (knockout) (if (rng.bool()) rng.intIn(0, 30) to rng.intIn(0, 30) else 255 to 255) else null
        val laps = ArrayList<FitLap>()
        var t = T0
        var lastEnd = T0
        var totalPlaying = 0L
        var totalSideline = 0L
        for (p in 1..rng.intIn(2, 4)) {
            if (p > 1) t += if (rng.bool()) 0L else rng.intIn(1, 900).toLong()
            val playing = rng.intIn(30, 900)
            val sideline = if (modern) rng.intIn(0, 120) else 0
            val duration = playing + sideline
            val lapDev = HashMap(dev(0 to p.toLong(), 1 to rng.intIn(0, minOf(300, duration)).toLong()))
            if (modern) lapDev.putAll(dev(10 to playing.toLong(), 11 to sideline.toLong()))
            laps += FitLap(t, (if (modern) duration + rng.intIn(0, 600) else playing).toDouble(), lapDev)
            totalPlaying += playing
            totalSideline += sideline
            t += duration
            lastEnd = t
        }
        val sDev = HashMap(dev(2 to halfLen.toLong(), 3 to 2L, 4 to position.toLong()))
        if (score != null) sDev.putAll(dev(5 to score.first.toLong(), 6 to score.second.toLong()))
        if (et != null) sDev.putAll(dev(7 to et.toLong(), 8 to pens!!.first.toLong(), 9 to pens.second.toLong()))
        if (modern) sDev.putAll(dev(12 to totalPlaying, 13 to totalSideline))
        var dist = 0.0
        var lat = rng.intIn(-700_000_000, 700_000_000)
        var lon = rng.intIn(-2_000_000_000, 2_000_000_000)
        val records = (T0..lastEnd).map { s ->
            dist += rng.intIn(0, 60) / 10.0
            lat += rng.intIn(-300, 300)
            lon += rng.intIn(-300, 300)
            val noFix = rng.intIn(0, 19) == 0
            FitRecord(
                timestamp = s,
                latSemicircles = if (noFix) null else lat,
                lonSemicircles = if (noFix) null else lon,
                distanceM = if (rng.intIn(0, 9) == 0) null else dist,
                heartRate = if (rng.intIn(0, 9) == 0) null else rng.intIn(60, 200),
                enhancedSpeedMps = if (rng.intIn(0, 9) == 0) null else rng.intIn(0, 90) / 10.0,
                gpsAccuracyM = if (rng.intIn(0, 4) == 0) null else rng.intIn(1, 50).toDouble(),
            )
        }
        val elapsed = (lastEnd - T0 + rng.intIn(0, 60)).toDouble()
        val session = FitSession(T0, elapsed, dist, 140, 200, 9.0, rng.intIn(100, 2000).toDouble(), sDev)
        val a = FitActivity(
            FitTestSupport.fileId.copy(serialNumber = rng.next().toLong(), timeCreated = T0 + rng.intIn(0, 100)),
            listOf(session), laps, records, FitTestSupport.futbolDevData,
            FitTestSupport.futbolFields.shuffledBy(rng),
        )
        return Gen(a, halfLen, position, score, et, pens)
    }

    private fun <T> List<T>.shuffledBy(rng: Prng): List<T> {
        val m = toMutableList()
        for (i in m.indices.reversed()) {
            val j = rng.intIn(0, i)
            val x = m[i]; m[i] = m[j]; m[j] = x
        }
        return m
    }

    @Test
    fun mappingIsValid() {
        var shootouts = 0
        var older = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            val g = generate(rng)
            val where = "seed=$seed step=map"
            val r = assertIs<Result.Mapped>(FitImportMapper.map(g.a, null) { "00000000-0000-4000-8000-%012d".format(seed) }, where).record
            val v = MatchRecordValidator.validateBytes(MatchRecordCodec.encode(r))
            assertIs<MatchRecordValidator.Result.Valid>(v, "$where validator $v")
            assertEquals(g.a.laps.size, r.periods.size, where)
            for ((k, lap) in g.a.laps.withIndex()) {
                assertEquals(lap.dev[FitActivity.DevKey(FitTestSupport.DEV, 0)]!!.toInt(), r.periods[k].period, where)
                assertEquals(FitImportMapper.epochMs(lap.startTime!!), r.periods[k].kickoffEpochMs, where)
            }
            val s = r.settings
            assertEquals(listOf(g.halfLen, 2, g.position), listOf(s.halfLen, s.numPeriods, s.position), where)
            assertEquals(g.score != null, s.scoreOn, where)
            assertEquals(g.score?.let { TeamScore(it.first, it.second) }, r.score, where)
            assertEquals(g.et != null, s.knockoutAtKickoff, where)
            assertEquals(if (g.et != null && g.et > 0) g.et else minOf(15, g.halfLen), s.etLen, where)
            val wantShootout = g.pens?.takeIf { it.first != 255 }?.let { RecordShootout(it.first, it.second, null) }
            assertEquals(wantShootout, r.shootout, where)
            if (wantShootout != null) shootouts++
            if (g.a.laps[0].dev.size == 2) older++

            // Without the Garmin_App developer data id and fields: Not a Futbol activity.
            val noDev = g.a.copy(developerDataIds = emptyList())
            val otherApp = g.a.copy(developerDataIds = listOf(FitActivity.DevDataId(0, "%08x-0000-4000-8000-000000000000".format(seed), 1)))
            val drop = if (rng.bool()) "half_length" else "period"
            val noField = g.a.copy(fieldDescriptions = g.a.fieldDescriptions.filter { it.name != drop })
            for ((name, x) in listOf("no developer data id" to noDev, "other app id" to otherApp, "no $drop description" to noField)) {
                assertEquals(Result.NotFutbol, FitImportMapper.map(x, null), "$where $name")
            }
        }
        assertTrue(shootouts > 10 && older > 10, "coverage shootouts=$shootouts older=$older")
    }
}
