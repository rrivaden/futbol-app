import Toybox.Lang;
import Toybox.Math;
// Core layout math (design: "Format, Units, HrZones, Layout (core)"; Req 3.7, 3.8, 6.9).
// Pure functions over plain Numbers: no WatchUi, no Graphics calls. Views pass the
// screen size and shape (dc.getWidth/getHeight, DeviceSettings.screenShape) and a
// list of font heights; the font-height tables below are plain constants.
// One horizontal text band. The band's rectangle is
// [(w - maxWidth) / 2, y, maxWidth, height], horizontally centred.
class Row {
    var y as Number;         // top edge, px from the top of the screen
    var height as Number;    // font height of the row, px
    var maxWidth as Number;  // widest text that fits inside the screen at this row, px
    function initialize(y as Number, height as Number, maxWidth as Number) {
        self.y = y;
        self.height = height;
        self.maxWidth = maxWidth;
    }
}
module Layout {
    const GAP = 2;     // vertical gap between rows, px
    const MARGIN = 4;  // horizontal inset from the screen edge on each side, px
    // vivoactive3m font heights (px), ww font set. Source: SDK 9.3.0 device reference
    // doc/docs/Device_Reference/vivoactive3m.html ("Fonts" table) and
    // ~/.Garmin/ConnectIQ/Devices/vivoactive3m/simulator.json (fonts, fontSet "ww"):
    // XTINY NOTO_SANS_BOLD_16PX, TINY/SMALL _22PX, MEDIUM/LARGE _25PX, NUMBER_MILD _29PX,
    // NUMBER_MEDIUM _NMBR_48PX, NUMBER_HOT _NMBR_76PX, NUMBER_THAI_HOT _NMBR_94PX.
    // These are the nominal pixel sizes; the visual check on the watch (Req 3.8, 6.9)
    // confirms them against dc.getFontHeight().
    const VA3M_XTINY = 16;
    const VA3M_TINY = 22;
    const VA3M_SMALL = 22;
    const VA3M_MEDIUM = 25;
    const VA3M_LARGE = 25;
    const VA3M_NUMBER_MILD = 29;
    const VA3M_NUMBER_MEDIUM = 48;
    const VA3M_NUMBER_HOT = 76;
    const VA3M_NUMBER_THAI_HOT = 94;
    // Row font heights, top to bottom, for the vivoactive3m layouts.
    // Primary Data Page: score, Period label, Match Clock, Stoppage, HR + zone, distance.
    // Match Clock and HR use FONT_NUMBER_MEDIUM (Req 3.8).
    const VA3M_PRIMARY = [
        VA3M_SMALL, VA3M_SMALL, VA3M_NUMBER_MEDIUM, VA3M_SMALL, VA3M_NUMBER_MEDIUM, VA3M_MEDIUM
    ] as Array<Number>;
    // Paused Screen: "Sideline" title, Match Clock, Period + Stoppage, Playing Time.
    const VA3M_PAUSED = [
        VA3M_SMALL, VA3M_NUMBER_MEDIUM, VA3M_SMALL, VA3M_SMALL
    ] as Array<Number>;
    // Summary page 0: title, Playing Time, Elapsed, distance, avg/max HR, max speed,
    // calories, score. Period pages use the first 6 rows (title, duration, Playing Time,
    // distance, avg/max HR, max speed).
    const VA3M_SUMMARY = [
        VA3M_TINY, VA3M_TINY, VA3M_TINY, VA3M_TINY, VA3M_TINY, VA3M_TINY, VA3M_TINY, VA3M_TINY
    ] as Array<Number>;
    // Stacks one row per font height, top to bottom, centred vertically with GAP px
    // between rows. Round: maxWidth = floor(2 * sqrt(r^2 - d^2)) - 2 * MARGIN, where
    // r = min(w, h) / 2 and d is the distance from the screen centre to the row's
    // furthest horizontal edge. Rectangular: maxWidth = w - 2 * MARGIN.
    // Returns null when the rows do not fit: total height > h, a height <= 0, a row
    // edge outside the circle, or maxWidth <= 0. The caller then drops its
    // lowest-priority row and retries (Req 3.10).
    function rows(w as Number, h as Number, round as Boolean, fontHeights as Array<Number>) as Array<Row>? {
        var n = fontHeights.size();
        var total = 0;
        for (var i = 0; i < n; i++) {
            var fh = fontHeights[i];
            if (fh <= 0) {
                return null;
            }
            total += fh;
        }
        if (n > 1) {
            total += GAP * (n - 1);
        }
        if (w <= 0 || h <= 0 || total > h) {
            return null;
        }
        var result = [] as Array<Row>;
        var y = (h - total) / 2;
        var cy = h / 2.0;
        var r = (w < h ? w : h) / 2.0;
        for (var i = 0; i < n; i++) {
            var fh = fontHeights[i];
            var maxWidth;
            if (round) {
                var dTop = (y - cy).abs();
                var dBottom = (y + fh - cy).abs();
                var d = dTop > dBottom ? dTop : dBottom;
                if (d >= r) {
                    return null;
                }
                var chord = 2.0 * Math.sqrt(r * r - d * d);
                maxWidth = Math.floor(chord).toNumber() - 2 * MARGIN;
            } else {
                maxWidth = w - 2 * MARGIN;
            }
            if (maxWidth <= 0) {
                return null;
            }
            result.add(new Row(y, fh, maxWidth));
            y += fh + GAP;
        }
        return result;
    }
}
