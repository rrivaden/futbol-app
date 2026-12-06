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
    // Summary row sets with the Sideline rows (in-match-focus-loss-hardening
    // design section 5), vivoactive3m geometry: FONT_SMALL 22 px, FONT_XTINY
    // 16 px, ROW_H 24, BAR_H + 4 = 10, header = 22 + 4 + HEADER_PAD 4 = 30.
    // Totals: header + 7 rows (212 px); Period: 9 rows (194 px). Nothing is
    // dropped by SummaryView._fitRows.
    (:test)
    function layoutSanitySummarySidelineRowsFit(logger as Test.Logger) as Boolean {
        var totals = [30, 24, 24, 24, 24, 24, 24, 24] as Array<Number>;
        var period = [22, 16, 24, 10, 24, 24, 10, 24, 24] as Array<Number>;
        var rt = Layout.rows(240, 240, true, totals);
        var rp = Layout.rows(240, 240, true, period);
        var okT = rt != null && rt.size() == 8 && rt[0].y == 14 && rt[7].y + rt[7].height == 226;
        var okP = rp != null && rp.size() == 9 && rp[0].y == 23 && rp[8].y + rp[8].height == 217;
        if (!okT || !okP) {
            logger.error("summary sideline rows: totals=" + okT + " period=" + okP);
        }
        return okT && okP;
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
