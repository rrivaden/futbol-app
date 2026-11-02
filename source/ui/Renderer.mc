import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;
// Drawing helpers shared by the views (design: "Format, Units, HrZones,
// Layout (core)" last bullet; Req 3.7, 3.8, 7.4). Layout.rows gives the row
// rectangles; these helpers pick a font per row by measuring with the dc at
// runtime (dc.getTextWidthInPixels, dc.getFontHeight), since the VA3M_* tables
// in Layout are nominal heights.
//
// Font ladders run from the font a row was sized for down to the smallest one
// allowed. NUMBER_LADDER ends at FONT_NUMBER_MEDIUM, so the Match Clock and HR
// never go below it (Req 3.8): if even that is too wide it is still used.
// All APIs here are API 1.0.0 except drawArc (1.2.0); minApiLevel is 3.2.0.
module Renderer {
    // Match Clock and HR (Req 3.8). FONT_NUMBER_HOT is used only when the row
    // is tall enough for it (rows sized from VA3M_NUMBER_MEDIUM never are).
    const PRIMARY_LADDER = [Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM]
        as Array<Graphics.FontDefinition>;
    // Secondary values and labels sized for FONT_MEDIUM (distance, speed...).
    const VALUE_LADDER = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY,
        Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
    // Rows sized for FONT_SMALL / FONT_TINY (Period label, stoppage, Summary).
    const SMALL_LADDER = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY]
        as Array<Graphics.FontDefinition>;
    const INDICATOR_SIZE = 14;   // px, height of the lock / no-GPS icons
    // Measured font heights, for Layout.rows.
    function fontHeights(dc as Graphics.Dc, fonts as Array<Graphics.FontDefinition>) as Array<Number> {
        var out = [] as Array<Number>;
        for (var i = 0; i < fonts.size(); i++) {
            out.add(dc.getFontHeight(fonts[i]));
        }
        return out;
    }
    // First font in the ladder that fits the row: measured height <= row
    // height and text width <= maxWidth. The last font (the floor) when none
    // fits, so a value is never drawn smaller than the ladder allows.
    function fitFont(dc as Graphics.Dc, text as String, row as Row,
            ladder as Array<Graphics.FontDefinition>) as Graphics.FontDefinition {
        var n = ladder.size();
        for (var i = 0; i < n - 1; i++) {
            var f = ladder[i];
            if (dc.getFontHeight(f) <= row.height
                    && dc.getTextWidthInPixels(text, f) <= row.maxWidth) {
                return ladder[i];
            }
        }
        return ladder[n - 1];
    }
    // Draws text centred in the row (horizontally on the screen centre,
    // vertically on the row centre) in the given colour on a transparent
    // background. Returns the font used.
    function drawInRow(dc as Graphics.Dc, row as Row, text as String,
            ladder as Array<Graphics.FontDefinition>, color as Graphics.ColorType) as Graphics.FontDefinition {
        var font = fitFont(dc, text, row, ladder);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, row.y + row.height / 2, font, text,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        return font;
    }
    // Layout for the current screen from its real size and shape (Req 3.7).
    function rows(dc as Graphics.Dc, fontHeights as Array<Number>) as Array<Row>? {
        var round = System.getDeviceSettings().screenShape == System.SCREEN_SHAPE_ROUND;
        return Layout.rows(dc.getWidth(), dc.getHeight(), round, fontHeights);
    }
    // Lock and no-GPS icons side by side, centred horizontally on the screen,
    // vertically centred at cy. Draws nothing when neither applies. On a
    // 240 px round screen cy = 12 keeps both inside the circle above the
    // primary page's first row.
    function drawIndicators(dc as Graphics.Dc, cy as Number, locked as Boolean, noGps as Boolean) as Void {
        if (!locked && !noGps) {
            return;
        }
        var gap = 4;
        var lockW = 10;
        var gpsW = noGps ? dc.getTextWidthInPixels("GPS", Graphics.FONT_XTINY) : 0;
        var total = (locked ? lockW : 0) + gpsW + ((locked && noGps) ? gap : 0);
        var x = (dc.getWidth() - total) / 2;
        if (locked) {
            drawLock(dc, x, cy - INDICATOR_SIZE / 2);
            x += lockW + gap;
        }
        if (noGps) {
            drawNoGps(dc, x, cy);
        }
    }
    // 10 x 14 px padlock: 6 px shackle arc over an 8 px filled body.
    function drawLock(dc as Graphics.Dc, x as Number, y as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawArc(x + 5, y + 6, 3, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
        dc.drawLine(x + 2, y + 6, x + 2, y + 7);
        dc.drawLine(x + 8, y + 6, x + 8, y + 7);
        dc.setPenWidth(1);
        dc.fillRectangle(x, y + 6, 10, 8);
    }
    // "GPS" in FONT_XTINY with a red strike-through, left edge at x,
    // vertically centred at cy.
    function drawNoGps(dc as Graphics.Dc, x as Number, cy as Number) as Void {
        var w = dc.getTextWidthInPixels("GPS", Graphics.FONT_XTINY);
        var h = dc.getFontHeight(Graphics.FONT_XTINY);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, cy, Graphics.FONT_XTINY, "GPS",
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(x, cy + h / 2 - 2, x + w, cy - h / 2 + 2);
        dc.setPenWidth(1);
    }
    // Icon (size isz, iconColor) + value (valueColor) + optional small label
    // (FONT_XTINY, Theme.MUTED) drawn as one group centred on cx, vertically
    // centred on y, within maxW px. The value font steps down the ladder
    // until the group fits; if it still does not fit the label is dropped.
    // Returns the group width actually drawn.
    // style = [isz, ladder, valueColor, label or null] (Monkey C allows at
    // most 9 parameters).
    function iconValue(dc as Graphics.Dc, cx as Number, y as Number, maxW as Number, sym as Symbol,
            iconColor as Number, value as String, style as Array) as Number {
        var isz = style[0] as Number;
        var ladder = style[1] as Array<Graphics.FontDefinition>;
        var valueColor = style[2] as Number;
        var label = style[3] as String?;
        var gap = 4;
        var lw = label != null ? gap + dc.getTextWidthInPixels(label, Graphics.FONT_XTINY) : 0;
        var font = ladder[ladder.size() - 1];
        for (var i = 0; i < ladder.size(); i++) {
            if (isz + gap + dc.getTextWidthInPixels(value, ladder[i]) + lw <= maxW) {
                font = ladder[i];
                break;
            }
        }
        var vw = dc.getTextWidthInPixels(value, font);
        if (isz + gap + vw + lw > maxW) {
            lw = 0;
        }
        var total = isz + gap + vw + lw;
        var x = cx - total / 2;
        Theme.icon(dc, sym, x + isz / 2, y, isz, iconColor, Theme.BG);
        var vc = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + isz + gap, y, font, value, vc);
        if (lw > 0 && label != null) {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + isz + gap + vw + gap, y, Graphics.FONT_XTINY, label, vc);
        }
        return total;
    }
    // Horizontal comparison bar centred on cx: a DIM track of w x h, and
    // inside it (1 px inset, so the track frame always shows and a full bar
    // still reads as a bar, not a line) an ACCENT fill of value / max from
    // the left. Track only when value is null or max <= 0.
    function bar(dc as Graphics.Dc, cx as Number, y as Number, w as Number, h as Number,
            value as Numeric?, max as Numeric?) as Void {
        var x = cx - w / 2;
        dc.setColor(Theme.DIM, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, y, w, h);
        if (value != null && max != null && max > 0 && value > 0) {
            var iw = w - 2;
            var fw = (iw * value.toFloat() / max.toFloat()).toNumber();
            if (fw > iw) {
                fw = iw;
            }
            if (fw < 1) {
                fw = 1;
            }
            dc.setColor(Theme.ACCENT, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x + 1, y + 1, fw, h - 2);
        }
    }
    // Chord width of the round screen (w x h, circle of min(w, h) / 2 at the
    // centre) for the band [top, bottom], minus Layout.MARGIN on each side;
    // w - 2 * MARGIN on a rectangular screen; 0 outside the circle.
    function chord(dc as Graphics.Dc, top as Number, bottom as Number) as Number {
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (System.getDeviceSettings().screenShape != System.SCREEN_SHAPE_ROUND) {
            return w - 2 * Layout.MARGIN;
        }
        var cy = h / 2.0;
        var rad = (w < h ? w : h) / 2.0;
        var dTop = (top - cy).abs();
        var dBottom = (bottom - cy).abs();
        var d = dTop > dBottom ? dTop : dBottom;
        if (d >= rad) {
            return 0;
        }
        var maxW = Math.floor(2.0 * Math.sqrt(rad * rad - d * d)).toNumber() - 2 * Layout.MARGIN;
        return maxW > 0 ? maxW : 0;
    }
    // The one long Period name (extra-time-and-penalties Req 4.1, 4.8), from
    // Periods.kind: "1st half" / "2nd half" when the Match has two halves,
    // "Period n" otherwise, "1st ET half" / "2nd ET half" for the ET Halves.
    // Used by headers, Break hints, End-half items and confirmations.
    function periodName(period as Number, numPeriods as Number) as String {
        var id;
        switch (Periods.kind(period, numPeriods)) {
            case Periods.HALF_1:
                id = Rez.Strings.Half1st;
                break;
            case Periods.HALF_2:
                id = Rez.Strings.Half2nd;
                break;
            case Periods.ET_1:
                id = Rez.Strings.EtHalf1st;
                break;
            case Periods.ET_2:
                id = Rez.Strings.EtHalf2nd;
                break;
            default:
                return Lang.format(WatchUi.loadResource(Rez.Strings.PeriodFormat) as String, [period]);
        }
        return WatchUi.loadResource(id) as String;
    }
    // End-of-half text for a Periods.EndKind: the banner ("HALF TIME",
    // "FULL TIME", "ET HALF TIME", "END OF ET") or, with prompt, the button
    // prompt title ("Half time?", "Full time?", "ET half time?", "End of ET?")
    // (Req 4.3 - 4.7, 11.3).
    function endText(kind as Periods.EndKind, prompt as Boolean) as String {
        var id;
        switch (kind) {
            case Periods.END_FULL_TIME:
                id = prompt ? Rez.Strings.FullPrompt : Rez.Strings.FullTimeBanner;
                break;
            case Periods.END_ET_HALF_TIME:
                id = prompt ? Rez.Strings.EtHalfPrompt : Rez.Strings.EtHalfTimeBanner;
                break;
            case Periods.END_OF_ET:
                id = prompt ? Rez.Strings.EndOfEtPrompt : Rez.Strings.EndOfEtBanner;
                break;
            default:
                id = prompt ? Rez.Strings.HalfPrompt : Rez.Strings.HalfTimeBanner;
                break;
        }
        return WatchUi.loadResource(id) as String;
    }
    // Break screen title for a Periods.BreakKind: "HALF TIME", "EXTRA TIME",
    // "ET HALF TIME" or "FULL TIME" (Req 1.6, 2.1, 2.4, 11.4).
    function breakTitle(kind as Periods.BreakKind) as String {
        var id;
        switch (kind) {
            case Periods.BREAK_ET:
                id = Rez.Strings.ExtraTimeTitle;
                break;
            case Periods.BREAK_ET_HALF_TIME:
                id = Rez.Strings.EtHalfTimeBanner;
                break;
            case Periods.BREAK_FULL_TIME:
                id = Rez.Strings.FullTimeBanner;
                break;
            default:
                id = Rez.Strings.HalfTimeBanner;
                break;
        }
        return WatchUi.loadResource(id) as String;
    }
    // Scored / missed marks for the Shootout Screen, drawn with lines because
    // the vivoactive3m fonts have no "✓" / "✗" glyphs (design: Research notes,
    // Glyphs). Centred on (cx, cy), size s px, in color.
    function tick(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        Theme.check(dc, cx, cy, s, color);
    }
    function cross(dc as Graphics.Dc, cx as Number, cy as Number, s as Number, color as Number) as Void {
        Theme.cross(dc, cx, cy, s, color);
    }
    // "End 1st half" / "End 2nd half" / "End Period 3" / "End 1st ET half"
    // (Match Menu, half prompt, Paused End half button), or with confirm the
    // "End 1st half?" Confirmation text.
    function endHalfLabel(period as Number, numPeriods as Number, confirm as Boolean) as String {
        var fmt = WatchUi.loadResource(confirm ? Rez.Strings.EndHalfConfirmFormat : Rez.Strings.EndHalfFormat) as String;
        return Lang.format(fmt, [periodName(period, numPeriods)]);
    }
    // Count-down marker for the Match Clock: a small filled down-triangle and
    // "left" (Rez.Strings.ClockLeft), centred on (cx, cy) in font / color.
    const DOWN_TRI = 8;   // px, triangle width
    function drawCountDownHint(dc as Graphics.Dc, cx as Number, cy as Number,
            font as Graphics.FontDefinition, color as Number) as Void {
        var text = WatchUi.loadResource(Rez.Strings.ClockLeft) as String;
        var x = cx - countDownHintWidth(dc, font, text) / 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([[x, cy - 3], [x + DOWN_TRI, cy - 3], [x + DOWN_TRI / 2, cy + 3]]
            as Array<[Numeric, Numeric]>);
        dc.drawText(x + DOWN_TRI + 3, cy, font, text, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }
    function countDownHintWidth(dc as Graphics.Dc, font as Graphics.FontDefinition, text as String) as Number {
        return DOWN_TRI + 3 + dc.getTextWidthInPixels(text, font);
    }
}
