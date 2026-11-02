// Feature: futbol-activity-tracker, Property 20: Layout fits the screen
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module LayoutPropertyTests {
    // Property 20: for any w = h in [208, 454] with a round shape (and any w, h in
    // [148, 454] rectangular), and font heights in [10, h/4], every row returned by
    // Layout.rows satisfies: its rectangle [(w - maxWidth)/2, y, maxWidth, height]
    // has all four corners inside the screen's circle (or rectangle), rows do not
    // overlap, and maxWidth > 0. If no fit exists, the result is null. For the
    // vivoactive3m font-height table (240x240 round), the primary and paused
    // layouts are non-null.
    // **Validates: Requirements 3.7, 3.8, 6.9**
    //
    // The oracle is independent of Layout's float math: it recomputes the centred
    // stack in integers and decides "fits" from the design rule using doubled
    // coordinates (R2 = 2r = min(w, h), D2 = 2d = |2*edge - h|). A round row fits iff
    // floor(chord) - 2*MARGIN > 0, i.e. chord >= 2*MARGIN + 1, i.e.
    // R2^2 - D2^2 >= (2*MARGIN + 1)^2 (all exact integers).
    (:test)
    module LayoutProperty {
        const SEEDS = 100;
        const STEPS = 2;      // cases per seed per test function
        const MAX_ROWS = 8;   // the Summary page has 8 rows

        function describe(w as Number, h as Number, round as Boolean, fh as Array<Number>) as String {
            return w + "x" + h + (round ? " round" : " rect") + " fonts=" + fh.toString();
        }

        // Font heights in [10, h/4], 1..MAX_ROWS rows.
        function genFonts(rng as Prng, h as Number) as Array<Number> {
            var n = rng.intIn(1, MAX_ROWS);
            var fh = [] as Array<Number>;
            for (var i = 0; i < n; i++) {
                fh.add(rng.intIn(10, h / 4));
            }
            return fh;
        }

        // True when the design's fit rule says the stack fits.
        function expectFit(w as Number, h as Number, round as Boolean, fh as Array<Number>) as Boolean {
            var n = fh.size();
            var total = 0;
            for (var i = 0; i < n; i++) {
                total += fh[i];
            }
            total += Layout.GAP * (n - 1);
            if (total > h) {
                return false;
            }
            if (!round) {
                return w - 2 * Layout.MARGIN > 0;
            }
            var r2 = w < h ? w : h;
            var minChord = 2 * Layout.MARGIN + 1;
            var y = (h - total) / 2;
            for (var i = 0; i < n; i++) {
                var dTop = (2 * y - h).abs();
                var dBottom = (2 * (y + fh[i]) - h).abs();
                var d2 = dTop > dBottom ? dTop : dBottom;
                if (r2 * r2 - d2 * d2 < minChord * minChord) {
                    return false;
                }
                y += fh[i] + Layout.GAP;
            }
            return true;
        }

        // Returns null when the case holds, otherwise a failure reason.
        function check(w as Number, h as Number, round as Boolean, fh as Array<Number>) as String? {
            var rows = Layout.rows(w, h, round, fh);
            var fits = expectFit(w, h, round, fh);
            if (rows == null) {
                return fits ? "null but a fit exists" : null;
            }
            if (!fits) {
                return "non-null but the stack does not fit";
            }
            var n = fh.size();
            if (rows.size() != n) {
                return "row count " + rows.size() + " != " + n;
            }
            var cx = w / 2.0d;
            var cy = h / 2.0d;
            var r = (w < h ? w : h) / 2.0d;
            for (var i = 0; i < n; i++) {
                var row = rows[i];
                if (row.height != fh[i]) {
                    return "row " + i + " height " + row.height + " != " + fh[i];
                }
                if (row.maxWidth <= 0) {
                    return "row " + i + " maxWidth " + row.maxWidth + " <= 0";
                }
                // In order, no overlap, exact GAP spacing.
                if (i > 0 && rows[i - 1].y + rows[i - 1].height + Layout.GAP != row.y) {
                    return "row " + i + " y " + row.y + " not GAP below row " + (i - 1);
                }
                var x0 = (w - row.maxWidth) / 2.0d;
                var x1 = x0 + row.maxWidth;
                var y0 = row.y.toDouble();
                var y1 = y0 + row.height;
                if (x0 < 0 || x1 > w || y0 < 0 || y1 > h) {
                    return "row " + i + " outside the screen rectangle";
                }
                if (round) {
                    var dx = x0 - cx;  // |x1 - cx| == |x0 - cx| by symmetry
                    var dyTop = y0 - cy;
                    var dyBottom = y1 - cy;
                    var r2 = r * r;
                    if (dx * dx + dyTop * dyTop > r2 || dx * dx + dyBottom * dyBottom > r2) {
                        return "row " + i + " corner outside the circle (y=" + row.y + " maxW=" + row.maxWidth + ")";
                    }
                }
            }
            // Vertically centred: top and bottom margins differ by at most 1 px.
            var top = rows[0].y;
            var bottom = h - (rows[n - 1].y + rows[n - 1].height);
            if (top < 0 || bottom < top || bottom - top > 1) {
                return "not centred: top " + top + " bottom " + bottom;
            }
            return null;
        }

        // Runs seeds [from, to] for one screen shape.
        function run(logger as Test.Logger, round as Boolean, from as Number, to as Number) as Boolean {
            for (var seed = from; seed <= to; seed++) {
                var rng = new Prng(seed);
                for (var step = 0; step < STEPS; step++) {
                    var w;
                    var h;
                    if (round) {
                        w = rng.intIn(208, 454);
                        h = w;
                    } else {
                        w = rng.intIn(148, 454);
                        h = rng.intIn(148, 454);
                    }
                    var fh = genFonts(rng, h);
                    var err = check(w, h, round, fh);
                    if (err != null) {
                        logger.error("seed " + seed + " step " + step + ": " + describe(w, h, round, fh) + ": " + err);
                        return false;
                    }
                }
            }
            return true;
        }
    }

    (:test)
    function layoutPropertyRoundA(logger as Test.Logger) as Boolean {
        return LayoutProperty.run(logger, true, 1, LayoutProperty.SEEDS / 2);
    }

    (:test)
    function layoutPropertyRoundB(logger as Test.Logger) as Boolean {
        return LayoutProperty.run(logger, true, LayoutProperty.SEEDS / 2 + 1, LayoutProperty.SEEDS);
    }

    (:test)
    function layoutPropertyRectA(logger as Test.Logger) as Boolean {
        return LayoutProperty.run(logger, false, 1, LayoutProperty.SEEDS / 2);
    }

    (:test)
    function layoutPropertyRectB(logger as Test.Logger) as Boolean {
        return LayoutProperty.run(logger, false, LayoutProperty.SEEDS / 2 + 1, LayoutProperty.SEEDS);
    }

    // vivoactive3m tables on 240x240 round: primary and paused must be non-null (and
    // the Summary table too, Req 6.9), and every row passes the same checks.
    (:test)
    function layoutPropertyVa3mTables(logger as Test.Logger) as Boolean {
        var tables = [Layout.VA3M_PRIMARY, Layout.VA3M_PAUSED, Layout.VA3M_SUMMARY] as Array<Array<Number>>;
        for (var t = 0; t < tables.size(); t++) {
            if (Layout.rows(240, 240, true, tables[t]) == null) {
                logger.error("va3m table " + t + " is null on 240x240 round");
                return false;
            }
            var err = LayoutProperty.check(240, 240, true, tables[t]);
            if (err != null) {
                logger.error("va3m table " + t + ": " + err);
                return false;
            }
        }
        return true;
    }
}
