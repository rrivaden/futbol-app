// Feature: extra-time-and-penalties, Property 15: Score line format
//
// For any Match score home, away (or null when score tracking is off) and
// Shootout Score ph, pa in 0..30 (or null when no Shootout), Format.scoreLine
// returns "home-away" with no Shootout, "home-away (ph-pa pen)" with both,
// "Pens ph-pa" with only a Shootout, and null with neither. A pair counts as
// present only when both of its values are non-null. The result is ASCII only.
// Validates: Requirements 7.3, 7.4
//
// Each iteration builds its own Prng from (base seed + iteration), so a logged
// seed replays exactly. Each value is null or 0 with probability 1/5 each, so
// zeros and half-null pairs occur often; a fixed table pins those edges too.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FormatScoreLinePropertyTests {
    (:test)
    module ScoreLineModel {
        const ITERATIONS = 100;
        const SEED = 15000;
        // null (1/5), 0 (1/5), or uniform 0..30 (3/5).
        function nullableScore(rng as Prng) as Number? {
            var mode = rng.intIn(0, 4);
            if (mode == 0) {
                return null;
            }
            if (mode == 1) {
                return 0;
            }
            return rng.intIn(0, 30);
        }
        // Reference built from the Property 15 table.
        function ref(h as Number?, a as Number?, ph as Number?, pa as Number?) as String? {
            if (h != null && a != null && ph != null && pa != null) {
                return h.toString() + "-" + a.toString() + " (" + ph.toString() + "-" + pa.toString() + " pen)";
            }
            if (h != null && a != null) {
                return h.toString() + "-" + a.toString();
            }
            if (ph != null && pa != null) {
                return "Pens " + ph.toString() + "-" + pa.toString();
            }
            return null;
        }
        // True when every char of s is in 0..127.
        function isAscii(s as String) as Boolean {
            var chars = s.toCharArray();
            for (var i = 0; i < chars.size(); i++) {
                if (chars[i].toNumber() > 127) {
                    return false;
                }
            }
            return true;
        }
        // Returns null on pass; builds the message only on failure.
        function check(h as Number?, a as Number?, ph as Number?, pa as Number?) as String? {
            var got = Format.scoreLine(h, a, ph, pa);
            var want = ref(h, a, ph, pa);
            if (!same(got, want)) {
                return "scoreLine(" + h + ", " + a + ", " + ph + ", " + pa + ") " + got + " != " + want;
            }
            if (got != null && !isAscii(got)) {
                return "scoreLine(" + h + ", " + a + ", " + ph + ", " + pa + ") non-ASCII: " + got;
            }
            return null;
        }
        // Null-safe string equality.
        function same(got as String?, want as String?) as Boolean {
            if (got == null) {
                return want == null;
            }
            return want != null && got.equals(want);
        }
    }

    // Feature: extra-time-and-penalties, Property 15: Score line format
    (:test)
    function scoreLineRandom(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ScoreLineModel.ITERATIONS; it++) {
            var seed = ScoreLineModel.SEED + it;
            var rng = new Prng(seed);
            var h = ScoreLineModel.nullableScore(rng);
            var a = ScoreLineModel.nullableScore(rng);
            var ph = ScoreLineModel.nullableScore(rng);
            var pa = ScoreLineModel.nullableScore(rng);
            var err = ScoreLineModel.check(h, a, ph, pa);
            if (err != null) {
                logger.error("Property 15 failed: seed " + seed + ", step 0: " + err);
                return false;
            }
        }
        return true;
    }

    // Feature: extra-time-and-penalties, Property 15: Score line format
    // Edges: zeros, max 30, each half-null pair, and all-null.
    (:test)
    function scoreLineEdges(logger as Test.Logger) as Boolean {
        var cases = [
            [0, 0, null, null, "0-0"],
            [0, 0, 0, 0, "0-0 (0-0 pen)"],
            [null, null, 0, 0, "Pens 0-0"],
            [30, 30, 30, 30, "30-30 (30-30 pen)"],
            [2, 2, 4, 3, "2-2 (4-3 pen)"],
            [2, 2, 4, null, "2-2"],
            [2, 2, null, 3, "2-2"],
            [2, null, 4, 3, "Pens 4-3"],
            [null, 2, 4, 3, "Pens 4-3"],
            [2, null, 4, null, null],
            [null, null, null, null, null]
        ];
        for (var i = 0; i < cases.size(); i++) {
            var c = cases[i];
            var got = Format.scoreLine(c[0] as Number?, c[1] as Number?, c[2] as Number?, c[3] as Number?);
            var want = c[4] as String?;
            if (!ScoreLineModel.same(got, want)) {
                logger.error("Property 15 failed: case " + i + ": " + got + " != " + want);
                return false;
            }
            var err = ScoreLineModel.check(c[0] as Number?, c[1] as Number?, c[2] as Number?, c[3] as Number?);
            if (err != null) {
                logger.error("Property 15 failed: case " + i + ": " + err);
                return false;
            }
        }
        return true;
    }
}
