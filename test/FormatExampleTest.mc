import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FormatExampleTests {
    // Example tests for Format (task 3.3). Validates: Requirements 3.1, 3.6.
    // Supersedes the former FormatSanityTest.mc.

    (:test)
    module FormatExampleHelpers {
        // Compares actual vs expected; logs both on mismatch.
        function expect(logger as Test.Logger, label as String, actual as String, expected as String) as Boolean {
            if (actual.equals(expected)) {
                return true;
            }
            logger.error(label + ": expected \"" + expected + "\" but got \"" + actual + "\"");
            return false;
        }
    }

    // "105:03": minutes keep >= 2 digits and grow past 99; sub-second part floors.
    (:test)
    function formatMmss10503(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "mmss(6303000)", Format.mmss(6303000), "105:03");
        ok = FormatExampleHelpers.expect(logger, "mmss(6303999)", Format.mmss(6303999), "105:03") && ok;
        ok = FormatExampleHelpers.expect(logger, "mmss(5999000)", Format.mmss(5999000), "99:59") && ok;
        ok = FormatExampleHelpers.expect(logger, "mmss(6000000)", Format.mmss(6000000), "100:00") && ok;
        return ok;
    }

    // "00:00": zero, sub-second values and negative input.
    (:test)
    function formatMmssZero(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "mmss(0)", Format.mmss(0), "00:00");
        ok = FormatExampleHelpers.expect(logger, "mmss(999)", Format.mmss(999), "00:00") && ok;
        ok = FormatExampleHelpers.expect(logger, "mmss(-5000)", Format.mmss(-5000), "00:00") && ok;
        return ok;
    }

    // Minute/second boundaries.
    (:test)
    function formatMmssBoundaries(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "mmss(59999)", Format.mmss(59999), "00:59");
        ok = FormatExampleHelpers.expect(logger, "mmss(60000)", Format.mmss(60000), "01:00") && ok;
        ok = FormatExampleHelpers.expect(logger, "mmss(2700000)", Format.mmss(2700000), "45:00") && ok;
        return ok;
    }

    // "--" for a null time.
    (:test)
    function formatMmssNull(logger as Test.Logger) as Boolean {
        return FormatExampleHelpers.expect(logger, "mmss(null)", Format.mmss(null), "--");
    }

    // Stoppage display "+mm:ss".
    (:test)
    function formatPlusMmss(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "plusMmss(65000)", Format.plusMmss(65000), "+01:05");
        ok = FormatExampleHelpers.expect(logger, "plusMmss(0)", Format.plusMmss(0), "+00:00") && ok;
        ok = FormatExampleHelpers.expect(logger, "plusMmss(6303500)", Format.plusMmss(6303500), "+105:03") && ok;
        return ok;
    }

    // metric: "--" for null regardless of decimals.
    (:test)
    function formatMetricNull(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "metric(null, 0)", Format.metric(null, 0), "--");
        ok = FormatExampleHelpers.expect(logger, "metric(null, 1)", Format.metric(null, 1), "--") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(null, 2)", Format.metric(null, 2), "--") && ok;
        return ok;
    }

    // metric: rounding to the requested number of decimals (non-halfway values).
    (:test)
    function formatMetricRounding(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "metric(1.26, 1)", Format.metric(1.26, 1), "1.3");
        ok = FormatExampleHelpers.expect(logger, "metric(1.24, 1)", Format.metric(1.24, 1), "1.2") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(7.6, 0)", Format.metric(7.6, 0), "8") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(7.4, 0)", Format.metric(7.4, 0), "7") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(2.0, 2)", Format.metric(2.0, 2), "2.00") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(0.0, 1)", Format.metric(0.0, 1), "0.0") && ok;
        return ok;
    }

    // metric: integers print exactly with 0 decimals, padded with decimals > 0.
    (:test)
    function formatMetricIntegers(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "metric(142, 0)", Format.metric(142, 0), "142");
        ok = FormatExampleHelpers.expect(logger, "metric(0, 0)", Format.metric(0, 0), "0") && ok;
        ok = FormatExampleHelpers.expect(logger, "metric(142, 1)", Format.metric(142, 1), "142.0") && ok;
        return ok;
    }

    // Period labels: "1H"/"2H" when Number of Periods <= 2.
    (:test)
    function formatPeriodLabelHalves(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "Periods.label(1, 2)", Periods.label(1, 2), "1H");
        ok = FormatExampleHelpers.expect(logger, "Periods.label(2, 2)", Periods.label(2, 2), "2H") && ok;
        ok = FormatExampleHelpers.expect(logger, "Periods.label(1, 1)", Periods.label(1, 1), "1H") && ok;
        return ok;
    }

    // Period labels: "P1".."P4" when Number of Periods > 2.
    (:test)
    function formatPeriodLabelNumbered(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "Periods.label(3, 4)", Periods.label(3, 4), "P3");
        ok = FormatExampleHelpers.expect(logger, "Periods.label(3, 3)", Periods.label(3, 3), "P3") && ok;
        ok = FormatExampleHelpers.expect(logger, "Periods.label(1, 4)", Periods.label(1, 4), "P1") && ok;
        ok = FormatExampleHelpers.expect(logger, "Periods.label(4, 4)", Periods.label(4, 4), "P4") && ok;
        return ok;
    }
    // Score line: the four cases of Req 7.3 / 7.4 (extra-time-and-penalties 1.6).
    (:test)
    function formatScoreLineCases(logger as Test.Logger) as Boolean {
        var ok = FormatExampleHelpers.expect(logger, "scoreLine(2, 2, null, null)", "" + Format.scoreLine(2, 2, null, null), "2-2");
        ok = FormatExampleHelpers.expect(logger, "scoreLine(2, 2, 4, 3)", "" + Format.scoreLine(2, 2, 4, 3), "2-2 (4-3 pen)") && ok;
        ok = FormatExampleHelpers.expect(logger, "scoreLine(null, null, 4, 3)", "" + Format.scoreLine(null, null, 4, 3), "Pens 4-3") && ok;
        ok = FormatExampleHelpers.expect(logger, "scoreLine(0, 0, 0, 0)", "" + Format.scoreLine(0, 0, 0, 0), "0-0 (0-0 pen)") && ok;
        if (Format.scoreLine(null, null, null, null) != null) {
            logger.error("scoreLine(null, null, null, null): expected null");
            ok = false;
        }
        return ok;
    }
}
