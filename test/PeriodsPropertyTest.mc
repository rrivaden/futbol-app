// Feature: extra-time-and-penalties, Property 2: One Period-naming rule
//
// For any n in 1..4 and Period p in 1..n+2: Periods.kind is ET_1 for
// p == n + 1, ET_2 for p == n + 2, and for p <= n the kind today's
// Renderer.periodName picked (HALF_1 / HALF_2 when n <= 2, else PERIOD_N);
// Periods.label is "ET1" / "ET2" for ET Halves and equals today's
// Format.periodLabel for p <= n. endKind and breakKind match their tables,
// with no Knockout input. lengthMin returns the ET Length exactly when p > n.
// Validates: Requirements 2.1, 2.4, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3
//
// The (n, p) space has 18 points, so it is checked exhaustively. lengthMin is
// also checked over seeded random half and ET minutes; each iteration builds
// its own Prng from (base seed + iteration), so a logged seed replays exactly.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module PeriodsPropertyTests {
    (:test)
    module PeriodsModel {
        const ITERATIONS = 100;
        const SEED = 2000;
        // Today's Format.periodLabel, copied as the reference for p <= n.
        function refLabel(p as Number, n as Number) as String {
            if (n <= 2) {
                return p.toString() + "H";
            }
            return "P" + p.toString();
        }
        // Today's Renderer.periodName kind rule, copied as the reference for p <= n.
        function refKind(p as Number, n as Number) as Periods.Kind {
            if (n <= 2 && p == 1) {
                return Periods.HALF_1;
            }
            if (n <= 2 && p == 2) {
                return Periods.HALF_2;
            }
            return Periods.PERIOD_N;
        }
        // endKind table.
        function refEnd(p as Number, n as Number) as Periods.EndKind {
            if (p < n) {
                return Periods.END_HALF_TIME;
            }
            if (p == n) {
                return Periods.END_FULL_TIME;
            }
            if (p == n + 1) {
                return Periods.END_ET_HALF_TIME;
            }
            return Periods.END_OF_ET;
        }
        // breakKind table (defined for p in 1..n+1: a break follows those Periods).
        function refBreak(p as Number, n as Number) as Periods.BreakKind {
            if (p < n) {
                return Periods.BREAK_HALF_TIME;
            }
            if (p == n) {
                return Periods.BREAK_ET;
            }
            return Periods.BREAK_ET_HALF_TIME;
        }
        // Checks kind, label, endKind and breakKind for one (p, n).
        function checkNaming(p as Number, n as Number) as String? {
            var where = "n " + n + " p " + p + ": ";
            var k = p <= n ? refKind(p, n) : (p == n + 1 ? Periods.ET_1 : Periods.ET_2);
            if (Periods.kind(p, n) != k) {
                return where + "kind " + Periods.kind(p, n) + " != " + k;
            }
            var l = p <= n ? refLabel(p, n) : (p == n + 1 ? "ET1" : "ET2");
            if (!Periods.label(p, n).equals(l)) {
                return where + "label " + Periods.label(p, n) + " != " + l;
            }
            if (Periods.endKind(p, n) != refEnd(p, n)) {
                return where + "endKind " + Periods.endKind(p, n) + " != " + refEnd(p, n);
            }
            if (p <= n + 1 && Periods.breakKind(p, n) != refBreak(p, n)) {
                return where + "breakKind " + Periods.breakKind(p, n) + " != " + refBreak(p, n);
            }
            return null;
        }
        // lengthMin is etMin when p > n and halfMin otherwise.
        function checkLength(p as Number, n as Number, halfMin as Number, etMin as Number) as String? {
            var want = p > n ? etMin : halfMin;
            var got = Periods.lengthMin(p, n, halfMin, etMin);
            if (got != want) {
                return "n " + n + " p " + p + " half " + halfMin + " et " + etMin + ": lengthMin " + got
                    + " != " + want;
            }
            return null;
        }
    }

    // Feature: extra-time-and-penalties, Property 2: One Period-naming rule
    (:test)
    function periodsNamingExhaustive(logger as Test.Logger) as Boolean {
        for (var n = 1; n <= 4; n++) {
            for (var p = 1; p <= n + 2; p++) {
                var err = PeriodsModel.checkNaming(p, n);
                if (err == null) {
                    err = PeriodsModel.checkLength(p, n, 45, 15);
                }
                if (err != null) {
                    logger.error("Property 2 failed (exhaustive): " + err);
                    return false;
                }
            }
        }
        return true;
    }

    // Feature: extra-time-and-penalties, Property 2: One Period-naming rule
    (:test)
    function periodsLengthRandom(logger as Test.Logger) as Boolean {
        for (var it = 0; it < PeriodsModel.ITERATIONS; it++) {
            var seed = PeriodsModel.SEED + it;
            var rng = new Prng(seed);
            var n = rng.intIn(1, 4);
            var halfMin = rng.intIn(1, 60);
            var etMin = rng.intIn(5, 30);
            for (var p = 1; p <= n + 2; p++) {
                var err = PeriodsModel.checkLength(p, n, halfMin, etMin);
                if (err != null) {
                    logger.error("Property 2 failed: seed " + seed + ", step " + p + ": " + err);
                    return false;
                }
            }
        }
        return true;
    }

    // Examples: "1H", "2H" (n = 2), "P3" (n = 3), "ET1", "ET2" (n = 2).
    (:test)
    function periodsLabelExamples(logger as Test.Logger) as Boolean {
        var cases = [[1, 2, "1H"], [2, 2, "2H"], [3, 3, "P3"], [3, 2, "ET1"], [4, 2, "ET2"]];
        for (var i = 0; i < cases.size(); i++) {
            var c = cases[i];
            var got = Periods.label(c[0] as Number, c[1] as Number);
            if (!got.equals(c[2])) {
                logger.error("label(" + c[0] + ", " + c[1] + ") " + got + " != " + c[2]);
                return false;
            }
        }
        return true;
    }
}
