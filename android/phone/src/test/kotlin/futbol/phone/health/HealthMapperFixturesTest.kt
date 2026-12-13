package futbol.phone.health
import android.app.Application
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import java.time.ZoneOffset
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
/**
 * Task 6.5: every `valid-*` Match_Record fixture through [HealthMapper] with the record count per
 * kind, and a seeded random loop over records derived from them (random subsets of route and HR
 * samples, random missing speeds) checking the same counts and the `[start, end)` sample rule.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class HealthMapperFixturesTest {
    private fun decode(bytes: ByteArray): MatchRecord = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record
    private val valid: List<Pair<String, MatchRecord>> by lazy {
        Fixtures.matchRecordFiles("valid-").map { it.name to decode(it.readBytes()) }
    }
    private fun inPeriod(r: MatchRecord, n: Int, t: Long) = r.periods[n].let { t >= it.kickoffEpochMs && t < it.endEpochMs }
    /** Checks counts per kind, the samples of every interval record and the session route of [r]. */
    private fun check(name: String, r: MatchRecord, rs: List<Record>) {
        if (!HealthMapper.shouldWrite(r)) {
            assertEquals(name, emptyList<Record>(), rs)
            return
        }
        val hrPeriods = r.periods.indices.filter { n -> r.hr.any { inPeriod(r, n, it.epochMs) } }
        val speedPeriods = r.periods.indices.filter { n -> r.route.any { it.speedMps != null && inPeriod(r, n, it.epochMs) } }
        val distance = if (r.totals.distanceM != null) 1 else 0
        val calories = if (r.totals.calories != null) 1 else 0
        assertEquals(name, 1, rs.count { it is ExerciseSessionRecord })
        assertEquals(name, hrPeriods.map { "${r.id}-hr-$it" }, rs.filterIsInstance<HeartRateRecord>().map { it.metadata.clientRecordId })
        assertEquals(name, speedPeriods.map { "${r.id}-speed-$it" }, rs.filterIsInstance<SpeedRecord>().map { it.metadata.clientRecordId })
        assertEquals(name, distance, rs.count { it is DistanceRecord })
        assertEquals(name, calories, rs.count { it is TotalCaloriesBurnedRecord })
        assertEquals(name, 1 + hrPeriods.size + speedPeriods.size + distance + calories, rs.size)
        assertEquals(name, rs.size, rs.map { it.metadata.clientRecordId }.toSet().size)
        val hrSamples = rs.filterIsInstance<HeartRateRecord>().sumOf { h ->
            h.samples.forEach { assertTrue(name, !it.time.isBefore(h.startTime) && it.time.isBefore(h.endTime)) }
            h.samples.size
        }
        assertEquals(name, r.hr.count { s -> r.periods.indices.any { inPeriod(r, it, s.epochMs) } }, hrSamples)
        rs.filterIsInstance<SpeedRecord>().forEach { s ->
            s.samples.forEach { assertTrue(name, !it.time.isBefore(s.startTime) && it.time.isBefore(s.endTime)) }
        }
        val route = (rs.filterIsInstance<ExerciseSessionRecord>().single().exerciseRouteResult as? ExerciseRouteResult.Data)
            ?.exerciseRoute?.route.orEmpty()
        assertEquals(name, r.route.count { it.epochMs >= r.startEpochMs && it.epochMs < r.endEpochMs }, route.size)
    }
    @Test
    fun everyValidFixtureMappedWithItsRecordCounts() {
        assertEquals("valid fixtures", 6, valid.size)
        for ((name, r) in valid) check(name, r, HealthMapper.map(r, ZoneOffset.UTC))
        // The fixed counts of the regulation fixture (session, HR per half, speed per half, distance, calories).
        val reg = valid.single { it.first == "valid-regulation.json" }.second
        assertEquals(7, HealthMapper.map(reg, ZoneOffset.UTC).size)
    }
    @Test
    fun randomSampleSubsetsKeepCountsAndBounds() {
        val rnd = Random(605)
        val synced = valid.map { it.second }.filter { HealthMapper.shouldWrite(it) }
        repeat(200) { i ->
            val base = synced[rnd.nextInt(synced.size)]
            val keep = rnd.nextDouble()
            val r = base.copy(
                route = base.route.filter { rnd.nextDouble() < keep }
                    .map { if (rnd.nextInt(4) == 0) it.copy(speedMps = null) else it },
                hr = base.hr.filter { rnd.nextDouble() < keep },
                totals = base.totals.copy(
                    distanceM = base.totals.distanceM.takeIf { rnd.nextBoolean() },
                    calories = base.totals.calories.takeIf { rnd.nextBoolean() },
                ),
            )
            val rs = HealthMapper.map(r, ZoneOffset.UTC)
            check("case $i (${base.id})", r, rs)
            assertEquals("case $i stable ids", rs.map { it.metadata.clientRecordId }, HealthMapper.map(r, ZoneOffset.UTC).map { it.metadata.clientRecordId })
        }
    }
}
