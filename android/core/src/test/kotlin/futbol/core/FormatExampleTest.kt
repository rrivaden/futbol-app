package futbol.core

import futbol.core.testfakes.FakeLogger
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

// Port of garmin/test/FormatExampleTest.mc (task 3.3; Requirements 3.1, 3.6), plus the Kotlin
// metric rules of the phase-4 plan (printf rounding, Float arguments, NaN/infinity, negative
// decimals, "-0").
class FormatExampleTest {
    @Test
    fun formatMmss10503() {
        assertEquals("105:03", Format.mmss(6303000))
        assertEquals("105:03", Format.mmss(6303999))
        assertEquals("99:59", Format.mmss(5999000))
        assertEquals("100:00", Format.mmss(6000000))
    }

    @Test
    fun formatMmssZero() {
        assertEquals("00:00", Format.mmss(0))
        assertEquals("00:00", Format.mmss(999))
        assertEquals("00:00", Format.mmss(-5000))
    }

    @Test
    fun formatMmssBoundaries() {
        assertEquals("00:59", Format.mmss(59999))
        assertEquals("01:00", Format.mmss(60000))
        assertEquals("45:00", Format.mmss(2700000))
    }

    @Test
    fun formatMmssNull() {
        assertEquals("--", Format.mmss(null))
    }

    @Test
    fun formatPlusMmss() {
        assertEquals("+01:05", Format.plusMmss(65000))
        assertEquals("+00:00", Format.plusMmss(0))
        assertEquals("+105:03", Format.plusMmss(6303500))
    }

    @Test
    fun formatMetricNull() {
        assertEquals("--", Format.metric(null, 0))
        assertEquals("--", Format.metric(null, 1))
        assertEquals("--", Format.metric(null, 2))
    }

    @Test
    fun formatMetricRounding() {
        assertEquals("1.3", Format.metric(1.26, 1))
        assertEquals("1.2", Format.metric(1.24, 1))
        assertEquals("8", Format.metric(7.6, 0))
        assertEquals("7", Format.metric(7.4, 0))
        assertEquals("2.00", Format.metric(2.0, 2))
        assertEquals("0.0", Format.metric(0.0, 1))
    }

    @Test
    fun formatMetricIntegers() {
        assertEquals("142", Format.metric(142, 0))
        assertEquals("0", Format.metric(0, 0))
        assertEquals("142.0", Format.metric(142, 1))
        assertEquals("4294967326", Format.metric(4294967326L, 0))
        assertEquals("142", Format.metric(142, -1))
    }

    // printf semantics: exact binary value, exact ties half to even (not "%.1f".format, half-up).
    @Test
    fun formatMetricPrintfRounding() {
        assertEquals("12.35", Format.metric(12.345, 2)) // 12.345 is just above the tie in binary
        assertEquals("0.2", Format.metric(0.15f, 1)) // Float 0.15 is above 0.15
        assertEquals("0.1", Format.metric(0.15, 1)) // Double 0.15 is below 0.15
        assertEquals("2", Format.metric(2.5, 0)) // exact tie, half to even
        assertEquals("4", Format.metric(3.5, 0))
        assertEquals("0.12", Format.metric(0.125, 2))
    }

    // Garmin uses "%.0f" for a non-integer with decimals < 0 (Format.mc), so scale 0.
    @Test
    fun formatMetricNegativeDecimals() {
        assertEquals("15", Format.metric(15.0, -1))
        assertEquals("16", Format.metric(15.6f, -3))
    }

    // printf prints "-0" for -0.4 and -0.0; the Kotlin port keeps that sign.
    @Test
    fun formatMetricNegativeZero() {
        assertEquals("-0", Format.metric(-0.4, 0))
        assertEquals("-0", Format.metric(-0.0, 0))
        assertEquals("-0.0", Format.metric(-0.04, 1))
        assertEquals("-1.5", Format.metric(-1.5, 1))
        assertEquals("0", Format.metric(0.4, 0))
    }

    @Test
    fun formatMetricNonFinite() {
        val log = FakeLogger()
        assertEquals("--", Format.metric(Double.NaN, 1, log))
        assertEquals("--", Format.metric(Double.POSITIVE_INFINITY, 0, log))
        assertEquals("--", Format.metric(Float.NEGATIVE_INFINITY, 2, log))
        assertEquals(3, log.count('D'))
    }

    @Test
    fun formatPeriodLabelHalves() {
        assertEquals("1H", Periods.label(1, 2))
        assertEquals("2H", Periods.label(2, 2))
        assertEquals("1H", Periods.label(1, 1))
    }

    @Test
    fun formatPeriodLabelNumbered() {
        assertEquals("P3", Periods.label(3, 4))
        assertEquals("P3", Periods.label(3, 3))
        assertEquals("P1", Periods.label(1, 4))
        assertEquals("P4", Periods.label(4, 4))
    }

    @Test
    fun formatScoreLineCases() {
        assertEquals("2-2", Format.scoreLine(2, 2, null, null))
        assertEquals("2-2 (4-3 pen)", Format.scoreLine(2, 2, 4, 3))
        assertEquals("Pens 4-3", Format.scoreLine(null, null, 4, 3))
        assertEquals("0-0 (0-0 pen)", Format.scoreLine(0, 0, 0, 0))
        assertNull(Format.scoreLine(null, null, null, null))
    }
}
