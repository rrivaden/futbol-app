package futbol.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

// Port of the value checks in garmin/test/FitSchemaTest.mc (secU16, stoppageSec, the 255
// sentinel) plus the MatchFacts rules of design "Ports": etLen 0 and pens 255 until played,
// null only without knockout fields, score null without score fields. The FIT id, name, type
// and message tables are Garmin-only and not ported.
class MatchFactsTest {
    @Test
    fun secU16SaturatesAndClamps() {
        val ins = listOf(0L, 999L, 1000L, 59999L, 65535999L, 65536000L, 70000000L, -1500L, Long.MAX_VALUE, Long.MIN_VALUE)
        val exp = listOf(0, 0, 1, 59, 65535, 65535, 65535, 0, 65535, 0)
        assertEquals(exp, ins.map { MatchFacts.secU16(it) })
    }

    @Test
    fun sentinels() {
        assertEquals(255, MatchFacts.PEN_NOT_PLAYED)
        assertEquals(0, MatchFacts.ET_NOT_PLAYED)
        assertEquals(65535, MatchFacts.UINT16_MAX)
    }

    private fun build(score: Pair<Int, Int>?, knockout: Boolean, et: Int?, pens: Pair<Int, Int>?) = MatchFacts.of(
        period = 3, stoppageMs = 59_999, lapPlayingMs = 1_234_567, lapSidelineMs = -5,
        totalPlayingMs = 80_000_000, totalSidelineMs = 61_000, halfLen = 45, numPeriods = 2, position = 3,
        score = score, knockoutFields = knockout, etLenPlayed = et, pens = pens,
    )

    @Test
    fun timeFactsUseSecU16() {
        val f = build(null, knockout = false, et = null, pens = null)
        assertEquals(3, f.period)
        assertEquals(59, f.stoppageSec)
        assertEquals(1234, f.lapPlayingSec)
        assertEquals(0, f.lapSidelineSec)
        assertEquals(65535, f.totalPlayingSec)
        assertEquals(61, f.totalSidelineSec)
        assertEquals(Triple(45, 2, 3), Triple(f.halfLen, f.numPeriods, f.position))
    }

    @Test
    fun knockoutOffGivesNullKnockoutFacts() {
        // Even with ET or pens passed, a session without knockout fields has none.
        val f = build(2 to 1, knockout = false, et = 15, pens = 4 to 3)
        assertNull(f.etLen)
        assertNull(f.penHome)
        assertNull(f.penAway)
        assertEquals(2, f.home)
        assertEquals(1, f.away)
    }

    @Test
    fun knockoutOnUsesSentinelsUntilPlayed() {
        val f = build(null, knockout = true, et = null, pens = null)
        assertEquals(0, f.etLen)
        assertEquals(255, f.penHome)
        assertEquals(255, f.penAway)
        assertNull(f.home)
        assertNull(f.away)
    }

    @Test
    fun knockoutOnCarriesPlayedValues() {
        val f = build(1 to 1, knockout = true, et = 15, pens = 0 to 0)
        assertEquals(15, f.etLen)
        assertEquals(0, f.penHome)  // a 0-0 Shootout stays distinct from 255
        assertEquals(0, f.penAway)
    }
}
