import Toybox.Lang;
// Period rules (design: "Periods (core, new module)"). Pure module, no WatchUi
// or device-only modules. p is the Period (1-based) and n is Number of Periods
// (Regulation Periods). Periods n + 1 and n + 2 are the ET Halves.
module Periods {
    // Period kinds for names. Regulation keeps today's naming rules.
    enum Kind { HALF_1, HALF_2, PERIOD_N, ET_1, ET_2 }
    // Break kinds (HalftimeView title and hint).
    enum BreakKind { BREAK_HALF_TIME, BREAK_ET, BREAK_ET_HALF_TIME, BREAK_FULL_TIME }
    // End-of-half text kinds (banner and button prompt).
    enum EndKind { END_HALF_TIME, END_FULL_TIME, END_ET_HALF_TIME, END_OF_ET }

    // True for an ET Half (p > n).
    function isEt(p as Number, n as Number) as Boolean {
        return p > n;
    }
    // True for the last Regulation Period (p == n).
    function isLastRegulation(p as Number, n as Number) as Boolean {
        return p == n;
    }
    // True for the 2nd ET Half (p == n + 2).
    function isLastEt(p as Number, n as Number) as Boolean {
        return p == n + 2;
    }
    // The one Period-naming function (Req 4.8):
    //   p == n + 1 -> ET_1;  p == n + 2 -> ET_2;
    //   n <= 2 and p == 1 -> HALF_1;  n <= 2 and p == 2 -> HALF_2;
    //   otherwise PERIOD_N.
    function kind(p as Number, n as Number) as Kind {
        if (p == n + 1) {
            return ET_1;
        }
        if (p == n + 2) {
            return ET_2;
        }
        if (n <= 2 && p == 1) {
            return HALF_1;
        }
        if (n <= 2 && p == 2) {
            return HALF_2;
        }
        return PERIOD_N;
    }
    // Compact Data Page label (Req 4.2): "1H"/"2H" (n <= 2), "P1".."P4"
    // (n > 2), "ET1"/"ET2" for ET Halves. For p <= n this is exactly the
    // label the removed Format.periodLabel returned.
    function label(p as Number, n as Number) as String {
        var k = kind(p, n);
        if (k == ET_1) {
            return "ET1";
        }
        if (k == ET_2) {
            return "ET2";
        }
        if (n <= 2) {
            return p.toString() + "H";
        }
        return "P" + p.toString();
    }
    // Period Length in minutes (Req 2.5): ET Length for an ET Half,
    // Half Length otherwise.
    function lengthMin(p as Number, n as Number, halfMin as Number, etMin as Number) as Number {
        return isEt(p, n) ? etMin : halfMin;
    }
    // Break kind for HALFTIME after Period p: p < n -> BREAK_HALF_TIME,
    // p == n -> BREAK_ET, p >= n + 1 -> BREAK_ET_HALF_TIME.
    function breakKind(p as Number, n as Number) as BreakKind {
        if (p < n) {
            return BREAK_HALF_TIME;
        }
        if (p == n) {
            return BREAK_ET;
        }
        return BREAK_ET_HALF_TIME;
    }
    // Banner / prompt text kind for Period p (Req 4.3 - 4.7, 11.3):
    //   p < n -> END_HALF_TIME; p == n -> END_FULL_TIME (whatever Knockout);
    //   p == n + 1 -> END_ET_HALF_TIME; p >= n + 2 -> END_OF_ET.
    function endKind(p as Number, n as Number) as EndKind {
        if (p < n) {
            return END_HALF_TIME;
        }
        if (p == n) {
            return END_FULL_TIME;
        }
        if (p == n + 1) {
            return END_ET_HALF_TIME;
        }
        return END_OF_ET;
    }
}
