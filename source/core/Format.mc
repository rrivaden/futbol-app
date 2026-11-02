import Toybox.Lang;

// Core text formatting (design: "Format, Units, HrZones, Layout (core)").
// Pure functions, no WatchUi or device-only modules.
module Format {

    const NO_VALUE = "--";

    // "--" for null; otherwise floor(ms / 1000) seconds as "mm:ss" with at least
    // two minute digits (e.g. 6303000 -> "105:03"). Negative input clamps to "00:00".
    function mmss(ms as Number?) as String {
        if (ms == null) {
            return NO_VALUE;
        }
        var totalS = ms < 0 ? 0 : ms / 1000;
        var minutes = totalS / 60;
        var seconds = totalS % 60;
        return minutes.format("%02d") + ":" + seconds.format("%02d");
    }

    // Match Clock value to display (Req 3.11), in ms for mmss(). Count up (or
    // countDown with halfMs <= 0): clockMs. Count down while clockMs < halfMs:
    // the remaining time rounded up to the whole second, so mmss() reads
    // "45:00" at kickoff and "00:01" in the last second. From Half Length on
    // the count-up value (clockMs) is shown, with the usual "+mm:ss" stoppage.
    // Display only: never used for match logic or FIT data.
    function displayClockMs(clockMs as Number, halfMs as Number, countDown as Boolean) as Number {
        if (!countDown || halfMs <= 0 || clockMs >= halfMs) {
            return clockMs;
        }
        var left = halfMs - (clockMs > 0 ? clockMs : 0);
        return ((left + 999) / 1000) * 1000;
    }
    // True when displayClockMs shows the remaining time (the "left" hint).
    function isCountingDown(clockMs as Number, halfMs as Number, countDown as Boolean) as Boolean {
        return countDown && halfMs > 0 && clockMs < halfMs;
    }
    // "+" + mmss(ms), used for the Stoppage display.
    function plusMmss(ms as Number) as String {
        return "+" + mmss(ms);
    }

    // "--" for null; otherwise the value with `decimals` digits after the point
    // (rounded). Integer types with decimals <= 0 are printed exactly.
    function metric(v as Numeric?, decimals as Number) as String {
        if (v == null) {
            return NO_VALUE;
        }
        if (decimals <= 0) {
            if (v instanceof Number || v instanceof Long) {
                return v.toString();
            }
            return v.toDouble().format("%.0f");
        }
        return v.toDouble().format("%." + decimals.toString() + "f");
    }
    // Summary score line (Req 7.3, 7.4; design Property 15). home/away null
    // means score tracking is off; penHome/penAway null means no Shootout.
    // A side counts as present only when both of its values are non-null.
    //   score, no Shootout: "2-2"
    //   score and Shootout: "2-2 (4-3 pen)"
    //   Shootout only:      "Pens 4-3"
    //   neither:            null
    // ASCII "-" only, so every device font has the glyph.
    function scoreLine(home as Number?, away as Number?, penHome as Number?, penAway as Number?) as String? {
        var pens = null as String?;
        if (penHome != null && penAway != null) {
            pens = penHome.toString() + "-" + penAway.toString();
        }
        if (home != null && away != null) {
            var score = home.toString() + "-" + away.toString();
            return pens == null ? score : score + " (" + pens + " pen)";
        }
        return pens == null ? null : "Pens " + pens;
    }
}
