import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module LayoutSanityTests {
    // Minimal sanity checks for Layout (task 3.8). The full fit property is task 3.9.
    (:test)
    function layoutSanityVa3mTablesFit(logger as Test.Logger) as Boolean {
        var tables = [Layout.VA3M_PRIMARY, Layout.VA3M_PAUSED, Layout.VA3M_SUMMARY] as Array<Array<Number>>;
        for (var t = 0; t < tables.size(); t++) {
            var rows = Layout.rows(240, 240, true, tables[t]);
            if (rows == null || rows.size() != tables[t].size()) {
                logger.error("table " + t + " does not fit 240x240 round");
                return false;
            }
            for (var i = 0; i < rows.size(); i++) {
                var row = rows[i];
                logger.debug("table " + t + " row " + i + ": y=" + row.y + " h=" + row.height + " maxW=" + row.maxWidth);
                if (row.maxWidth <= 0 || row.y < 0 || row.y + row.height > 240) {
                    return false;
                }
                if (i > 0 && rows[i - 1].y + rows[i - 1].height + Layout.GAP != row.y) {
                    return false;
                }
            }
        }
        return true;
    }
    (:test)
    function layoutSanityExamples(logger as Test.Logger) as Boolean {
        // Single 48 px row centred on 240 round: y = 96, d = 24, chord = floor(2*sqrt(14400-576)) = 235.
        var one = Layout.rows(240, 240, true, [48] as Array<Number>);
        var okOne = one != null && one[0].y == 96 && one[0].maxWidth == 235 - 2 * Layout.MARGIN;
        // Rectangular: full width minus margins.
        var rect = Layout.rows(200, 100, false, [20, 20] as Array<Number>);
        var okRect = rect != null && rect[0].y == 29 && rect[1].y == 51 && rect[1].maxWidth == 200 - 2 * Layout.MARGIN;
        // Too tall: null.
        var okTall = Layout.rows(240, 240, true, [120, 120] as Array<Number>) == null;
        var ok = okOne && okRect && okTall;
        if (!ok) {
            logger.error("layout examples: one=" + okOne + " rect=" + okRect + " tall=" + okTall);
        }
        return ok;
    }
}
