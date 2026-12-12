package futbol.core.fit

import futbol.core.fit.FitImportMapper.Result
import futbol.core.fit.FitTestSupport.T0
import futbol.core.fit.FitTestSupport.activity
import futbol.core.fit.FitTestSupport.dev
import futbol.core.fit.FitTestSupport.records
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import futbol.core.record.MatchRecordValidator
import futbol.core.record.RecordShootout
import futbol.core.record.TeamScore
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull

/** FitImportMapper from hand-built FitActivity values (task 6.27; design "Garmin FIT import"). */
class FitImportMapperTest {
    private val id = "11111111-2222-4333-8444-555555555555"
    private val f = FitImportMapper

    private fun regulation(sessionExtra: Map<FitActivity.DevKey, Long> = dev(5 to 2L, 6 to 1L), totals: Boolean = true) = activity(
        laps = listOf(
            FitLap(T0, 3660.0, dev(0 to 1L, 1 to 120L, 10 to 2700L, 11 to 60L)),
            FitLap(T0 + 3660, 2660.0, dev(0 to 2L, 1 to 50L, 10 to 2650L, 11 to 0L)),
        ),
        sessionDev = dev(2 to 45L, 3 to 2L, 4 to 3L) + sessionExtra + (if (totals) dev(12 to 5350L, 13 to 60L) else emptyMap()),
        records = records(T0, T0 + 6300),
        elapsedS = 6320.0,
    )

    private fun mapped(a: FitActivity, existing: String? = null): MatchRecord {
        val r = assertIs<Result.Mapped>(f.map(a, existing) { id }).record
        assertIs<MatchRecordValidator.Result.Valid>(MatchRecordValidator.validateBytes(MatchRecordCodec.encode(r)), "validator")
        return r
    }

    @Test
    fun regulationWithScore() {
        val r = mapped(regulation())
        val start = (T0 + 631_065_600L) * 1000
        assertEquals(id, r.id)
        assertEquals("garmin", r.app)
        assertEquals("17", r.appVersion)
        assertEquals("1-4024-3456789012-${T0 - 5}", r.importRef!!.fitActivityId)
        assertEquals(start, r.startEpochMs)
        assertEquals(start + 6_320_000, r.endEpochMs)
        assertNull(r.endReason)
        assertEquals(listOf(45, 2, 15, 3), listOf(r.settings.halfLen, r.settings.numPeriods, r.settings.etLen, r.settings.position))
        assertEquals(true, r.settings.scoreOn)
        assertEquals(false, r.settings.knockoutAtKickoff)
        assertEquals(TeamScore(2, 1), r.score)
        assertNull(r.shootout)
        val (p1, p2) = r.periods
        assertEquals(listOf(1L, start, start + 2_760_000, 2_760_000, 120_000, 2_700_000, 60_000),
            listOf(p1.period.toLong(), p1.kickoffEpochMs, p1.endEpochMs, p1.durationMs, p1.stoppageMs, p1.playingMs, p1.sidelineMs))
        assertEquals(listOf(2L, start + 3_660_000, start + 6_310_000, 2_650_000, 50_000, 2_650_000, 0),
            listOf(p2.period.toLong(), p2.kickoffEpochMs, p2.endEpochMs, p2.durationMs, p2.stoppageMs, p2.playingMs, p2.sidelineMs))
        // Records every 60 s: Period 1 holds records 0..46, Period 2 records 61..105.
        assertEquals(4600.0, p1.distanceM)
        assertEquals(4400.0, p2.distanceM)
        val hr1 = (0..46).map { 140 + it % 20 }
        assertEquals(((hr1.sum() + hr1.size / 2) / hr1.size), p1.avgHr)
        assertEquals(159, p1.maxHr)
        assertEquals(3.4, p1.maxSpeedMps)
        assertEquals(listOf(5_350_000L, 60_000L, 6_320_000L), listOf(r.totals.playingMs, r.totals.sidelineMs, r.totals.elapsedMs))
        assertEquals(listOf<Any?>(9000.0, 150, 182, 7.4, 812.0),
            listOf(r.totals.distanceM, r.totals.avgHr, r.totals.maxHr, r.totals.maxSpeedMps, r.totals.calories))
        assertEquals(47 + 45, r.route.size)
        assertEquals(106, r.hr.size)
        assertEquals(614_000_000.0 * 180 / 2147483648.0, r.route[0].lat)
        assertEquals(5.0, r.route[0].accuracyM)
    }

    @Test
    fun scoreOff() {
        val r = mapped(regulation(sessionExtra = emptyMap()))
        assertEquals(false, r.settings.scoreOn)
        assertNull(r.score)
    }

    @Test
    fun knockoutWithEtAndShootout() {
        val a = activity(
            laps = listOf(
                FitLap(T0, 600.0, dev(0 to 1L, 10 to 590L, 11 to 10L)),
                FitLap(T0 + 900, 600.0, dev(0 to 2L, 10 to 600L, 11 to 0L)),
                FitLap(T0 + 1800, 300.0, dev(0 to 3L, 10 to 300L, 11 to 0L)),
                FitLap(T0 + 2160, 300.0, dev(0 to 4L, 10 to 300L, 11 to 0L)),
            ),
            sessionDev = dev(2 to 10L, 3 to 2L, 4 to 0L, 5 to 1L, 6 to 1L, 7 to 5L, 8 to 4L, 9 to 3L, 12 to 1790L, 13 to 10L),
            records = records(T0, T0 + 2460),
            elapsedS = 2700.0,
        )
        val r = mapped(a)
        assertEquals(listOf(1, 2, 3, 4), r.periods.map { it.period })
        assertEquals(5, r.settings.etLen)
        assertEquals(true, r.settings.knockoutAtKickoff)
        assertEquals(RecordShootout(4, 3, null), r.shootout)
    }

    @Test
    fun etLengthZeroGivesTheDefaultCappedToHalfLength() {
        val a = activity(
            laps = listOf(FitLap(T0, 600.0, dev(0 to 1L, 10 to 600L, 11 to 0L)), FitLap(T0 + 900, 600.0, dev(0 to 2L, 10 to 600L, 11 to 0L))),
            sessionDev = dev(2 to 10L, 3 to 2L, 4 to 1L, 7 to 0L, 8 to 255L, 9 to 255L),
            records = records(T0, T0 + 1500),
            elapsedS = 1510.0,
        )
        val r = mapped(a)
        assertEquals(10, r.settings.etLen)
        assertEquals(true, r.settings.knockoutAtKickoff)
        assertNull(r.shootout, "pens 255 means not played")
        assertEquals(1_200_000L, r.totals.playingMs, "no fields 12 and 13: sum of the Periods")
        assertEquals(0L, r.totals.sidelineMs)
        val big = activity(laps = a.laps, sessionDev = dev(2 to 30L, 3 to 2L, 4 to 1L, 7 to 0L), records = a.records, elapsedS = 1510.0)
        assertEquals(15, mapped(big).settings.etLen)
    }

    @Test
    fun olderFileWithoutPlayingAndSidelineFields() {
        val a = activity(
            laps = listOf(FitLap(T0, 2700.4, dev(0 to 1L)), FitLap(T0 + 3600, 2700.0, dev(0 to 2L))),
            sessionDev = dev(2 to 45L, 3 to 2L, 4 to 0L),
            records = records(T0, T0 + 6300),
            elapsedS = 6400.0,
        )
        val r = mapped(a)
        assertEquals(listOf(2_700_400L, 2_700_000L), r.periods.map { it.playingMs })
        assertEquals(listOf(0L, 0L), r.periods.map { it.sidelineMs })
        assertEquals(listOf(2_700_400L, 2_700_000L), r.periods.map { it.durationMs })
        assertEquals(listOf(0L, 0L), r.periods.map { it.stoppageMs })
        assertEquals(5_400_400L, r.totals.playingMs)
    }

    @Test
    fun semicircles() {
        assertEquals(90.0, f.degrees(1 shl 30))
        assertEquals(-180.0, f.degrees(Int.MIN_VALUE))
        assertEquals(0.0, f.degrees(0))
        assertEquals((1_100_000_000L + 631_065_600L) * 1000, f.epochMs(1_100_000_000L))
    }

    @Test
    fun existingIdReused() {
        assertEquals("aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee", mapped(regulation(), "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee").id)
        val fresh = assertIs<Result.Mapped>(f.map(regulation(), null)).record.id
        assertEquals(36, fresh.length)
    }

    @Test
    fun failedCases() {
        val ok = regulation()
        assertEquals(Result.Failed("file_type"), f.map(ok.copy(fileId = ok.fileId.copy(type = 1)), null))
        assertEquals(Result.Failed("file_type"), f.map(ok.copy(fileId = ok.fileId.copy(type = null), developerDataIds = emptyList()), null))
        assertEquals(Result.Failed("session"), f.map(ok.copy(sessions = emptyList()), null))
        assertEquals(Result.Failed("file_id"), f.map(ok.copy(fileId = ok.fileId.copy(serialNumber = null)), null))
        assertEquals(Result.Failed("session.start_time"), f.map(ok.copy(sessions = listOf(ok.sessions[0].copy(startTime = null))), null))
        assertEquals(Result.Failed("half_length"), f.map(ok.copy(sessions = listOf(ok.sessions[0].copy(dev = dev(3 to 2L, 4 to 0L)))), null))
        assertEquals(Result.Failed("period"), f.map(ok.copy(laps = listOf(ok.laps[0].copy(dev = dev(10 to 1L)))), null))
        assertEquals(Result.Failed("lap.start_time"), f.map(ok.copy(laps = listOf(ok.laps[0].copy(startTime = null))), null))
    }

    @Test
    fun notFutbol() {
        val ok = regulation()
        val otherApp = listOf(FitActivity.DevDataId(0, "00000000-0000-0000-0000-000000000000", 1))
        assertEquals(Result.NotFutbol, f.map(ok.copy(developerDataIds = otherApp), null))
        assertEquals(Result.NotFutbol, f.map(ok.copy(developerDataIds = emptyList(), fieldDescriptions = emptyList()), null))
        assertEquals(Result.NotFutbol, f.map(ok.copy(fieldDescriptions = ok.fieldDescriptions.filter { it.name != "half_length" }), null))
        assertEquals(Result.NotFutbol, f.map(ok.copy(fieldDescriptions = ok.fieldDescriptions.filter { it.name != "period" }), null))
        // Fields from another developer data index do not count.
        assertEquals(Result.NotFutbol, f.map(ok.copy(fieldDescriptions = ok.fieldDescriptions.map { it.copy(devIndex = 1) }), null))
        // The Futbol check comes before the file_id parts.
        assertEquals(Result.NotFutbol, f.map(ok.copy(developerDataIds = otherApp, fileId = ok.fileId.copy(serialNumber = null)), null))
        // Upper-case application id is the same id.
        val upper = listOf(FitActivity.DevDataId(0, FitImportMapper.GARMIN_APP_ID.uppercase(), 17))
        assertIs<Result.Mapped>(f.map(ok.copy(developerDataIds = upper), id))
    }
}
