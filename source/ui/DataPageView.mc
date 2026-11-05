import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.UserProfile;
import Toybox.WatchUi;
// In-match Data Pages (design: "Views and delegates", rows DataPageView(page 0)
// and (page 1); Req 1.5, 3.1-3.10, 4.3, 12.1, 12.7). Colours and icons: Theme.
//
// Page 0 (primary), a fixed layout around the screen centre:
//   - progress ring at the edge (radius R - RING_INSET, pen RING_PEN): a DIM
//     full-circle track; the ACCENT fill starts at 12 o'clock and runs
//     clockwise in proportion to clockMs / Period Length (c.periodLengthMs():
//     Half Length, or ET Length in an ET Half). From Period Length on
//     (stoppage) the whole ring is Theme.STOPPAGE.
//   - top to bottom inside the ring: lock / no-GPS icons, score pills (only
//     when controller.scoreEnabled(): HOME pill left, AWAY pill right, the
//     same halves InputPolicy uses for goal taps), Period label (MUTED,
//     FONT_XTINY), Match Clock (FONT_NUMBER_HOT, else FONT_NUMBER_MEDIUM),
//     Stoppage "+mm:ss" (STOPPAGE, FONT_XTINY, blank while 0), distance with a
//     flag icon (FONT_TINY), heart + HR (FONT_NUMBER_MEDIUM) with a zone-colour
//     underline (HrZones.zoneFor with the cached zones; MUTED without a zone).
//   - fit (Req 3.7, 3.8): onLayout measures the fonts and places the stack
//     with explicit chord math against the content circle (radius
//     R - CONTENT_INSET, inside the ring). It tries, in order: every drop
//     level (first dropped first: score, Period, distance, Stoppage; Match
//     Clock and HR are never dropped), then the clock font (NUMBER_HOT, then
//     NUMBER_MEDIUM, the floor), then the clock centre from the screen centre
//     upwards. The first placement where every row fits is used. Number fonts
//     carry blank space above and below the digits, so their rows are trimmed
//     by NUM_TRIM_DIV of the font height on each side.
//
// Page 1, top to bottom (P1_ORDER, Layout.rows with the old drop logic):
//   time of day (MUTED), play icon + "Playing Time" label (MUTED), Playing
//   Time (TEXT), then chevrons + speed, chevrons + max speed ("Max km/h"
//   label) and flame + kcal (MUTED icons and units, TEXT values). Drop order: time of day (Req
//   3.10), label, calories, max speed, speed. Playing Time is never dropped.
// Lock and no-GPS icons are drawn above the first row on both pages.
//
// Missing values (null in the MetricsSnapshot) show "--" (Req 3.6). The view
// keeps the page index; DataPageDelegate (below) forwards swipes to it.
//
// Overlays: onUpdate ends with Toast.halfTimeIfDue, which pushes the HALF
// TIME banner once per end-of-half alert; the GOAL flash is pushed by
// MatchInputDelegate. Both pop themselves and never change MatchState
// (contract in the Toast.mc header).
class DataPageView extends WatchUi.View {
    // Page-1 row kinds (index into P1_FONTS and _rows).
    const K_TOD = 0;
    const K_PLAY_LABEL = 1;
    const K_PLAY = 2;
    const K_SPEED = 3;
    const K_MAX_SPEED = 4;
    const K_CAL = 5;
    const KIND_COUNT = 6;
    const PAGE_COUNT = 2;
    const P1_FONTS = [
        Graphics.FONT_TINY,           // K_TOD
        Graphics.FONT_XTINY,          // K_PLAY_LABEL
        Graphics.FONT_NUMBER_MEDIUM,  // K_PLAY
        Graphics.FONT_MEDIUM,         // K_SPEED
        Graphics.FONT_MEDIUM,         // K_MAX_SPEED
        Graphics.FONT_MEDIUM          // K_CAL
    ] as Array<Graphics.FontDefinition>;
    const P1_ORDER = [K_TOD, K_PLAY_LABEL, K_PLAY, K_SPEED, K_MAX_SPEED, K_CAL] as Array<Number>;
    const P1_DROP = [K_TOD, K_PLAY_LABEL, K_CAL, K_MAX_SPEED, K_SPEED] as Array<Number>;

    // Page-0 geometry.
    const RING_INSET = 4;       // ring centre line from the screen edge
    const RING_PEN = 6;
    const CONTENT_INSET = 12;   // content circle: R - 12 (inside the ring)
    const CHORD_MARGIN = 2;     // px kept clear of the content circle each side
    const NUM_TRIM_DIV = 8;     // number-font rows trimmed by fh / 8 top and bottom
    const ICON = 16;            // heart / flag size
    const IND_ICON = 14;        // lock / pin size
    const ICON_GAP = 4;
    const PILL_GAP = 8;
    const PILL_MAX_W = 60;
    const PILL_MIN_W = 36;
    const PILL_PAD = 4;         // pill height = FONT_SMALL height + PILL_PAD
    const UNDERLINE_H = 3;
    // Drop flags for page 0 (bit per optional row), in drop order.
    const D_SCORE = 1;
    const D_PERIOD = 2;
    const D_DIST = 4;
    const D_STOP = 8;
    const P0_DROP_LEVELS = [0, 1, 3, 7, 15] as Array<Number>;
    const CLOCK_LADDER = [Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM]
        as Array<Graphics.FontDefinition>;
    const HR_FONT = Graphics.FONT_NUMBER_MEDIUM;   // Req 3.8 floor
    const SMALL_FONT = Graphics.FONT_XTINY;        // Period, Stoppage
    const DIST_FONT = Graphics.FONT_TINY;
    const PILL_FONT = Graphics.FONT_SMALL;
    const INDICATOR_MIN_CY = 12;

    private var _c as MatchController;
    private var _settings as SettingsModel;
    private var _page as Number = 0;
    // Profile HR zones for HrZones.zoneFor. Null or invalid -> zoneFor returns
    // null and the HR underline is MUTED (Req 3.3). Read once in initialize
    // (UserProfile permission, Req 10.3).
    private var _zones as Array<Number>? = null;
    // Page-1 layout, computed in onLayout.
    private var _rows as Array<Row?> = new [KIND_COUNT] as Array<Row?>;
    private var _fh as Array<Number> = [] as Array<Number>;
    private var _laidOut as Boolean = false;
    private var _layoutScore as Boolean = false;  // scoreEnabled() the layout was built for
    private var _cy1 as Number = INDICATOR_MIN_CY;
    // Page-0 layout (centre y of each row; -1 = dropped), computed in onLayout.
    private var _cx as Number = 0;
    private var _cy as Number = 0;
    private var _ringR as Number = 0;
    private var _clockFont as Graphics.FontDefinition = Graphics.FONT_NUMBER_MEDIUM;
    private var _clockY as Number = 0;
    private var _indY as Number = INDICATOR_MIN_CY;
    private var _pillTop as Number = -1;
    private var _pillH as Number = 0;
    private var _pillW as Number = 0;
    private var _periodY as Number = -1;
    private var _stopY as Number = -1;
    private var _distY as Number = -1;
    private var _hrY as Number = 0;
    private var _hrBottom as Number = 0;   // bottom of the HR digits, for the underline
    // Device settings and strings, read in onLayout.
    private var _distUnits as Number = System.UNIT_METRIC;
    private var _paceUnits as Number = System.UNIT_METRIC;
    private var _is24 as Boolean = true;
    private var _distLabel as String = "";
    private var _speedLabel as String = "";
    private var _maxLabel as String = "";
    private var _kcalLabel as String = "";
    private var _playLabel as String = "";
    private var _leftText as String;   // Rez.Strings.ClockLeft, loaded once

    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _c = controller;
        _settings = settings;
        _leftText = WatchUi.loadResource(Rez.Strings.ClockLeft) as String;
        _zones = UserProfile.getHeartRateZones(UserProfile.HR_ZONE_SPORT_GENERIC);
    }

    // ---- Page index (used by DataPageDelegate) ------------------------------
    function getPage() as Number {
        return _page;
    }
    function getPageCount() as Number {
        return PAGE_COUNT;
    }
    function setPage(page as Number) as Void {
        if (page >= 0 && page < PAGE_COUNT) {
            _page = page;
        }
    }

    // ---- View lifecycle ------------------------------------------------------
    function onLayout(dc as Graphics.Dc) as Void {
        var ds = System.getDeviceSettings();
        _distUnits = ds.distanceUnits;
        _paceUnits = ds.paceUnits;
        _is24 = ds.is24Hour;
        var statDist = _distUnits == System.UNIT_STATUTE;
        var statPace = _paceUnits == System.UNIT_STATUTE;
        _distLabel = _str(statDist ? Rez.Strings.DpMi : Rez.Strings.DpKm);
        _speedLabel = _str(statPace ? Rez.Strings.DpMph : Rez.Strings.DpKmh);
        _maxLabel = _str(Rez.Strings.DpMax);
        _kcalLabel = _str(Rez.Strings.DpKcal);
        _playLabel = _str(Rez.Strings.DpPlayingTime);
        _fh = Renderer.fontHeights(dc, P1_FONTS);
        _computeLayout(dc);
    }
    function onUpdate(dc as Graphics.Dc) as Void {
        // The score pills exist only for a Match with score tracking (Req 12.1,
        // 12.7); rebuild if that changed since the last layout (new Match).
        if (!_laidOut || _layoutScore != _c.scoreEnabled()) {
            _computeLayout(dc);
        }
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var s = _c.snapshot();
        // No GPS: no fix yet, or below QUALITY_POOR (design "Error Handling"; Req 1.5).
        var q = s.gpsQuality;
        var noGps = q == null || q < Position.QUALITY_POOR;
        if (_page == 0) {
            _drawPrimary(dc, s);
            _drawIndicators(dc, _indY, _c.isLocked(), noGps);
        } else {
            _drawSecondary(dc, s);
            _drawIndicators(dc, _cy1, _c.isLocked(), noGps);
        }
        Toast.halfTimeIfDue(_c, _c.periodLengthMin());
    }

    // ---- Page 0 ----------------------------------------------------------------
    private function _drawPrimary(dc as Graphics.Dc, s as MetricsSnapshot) as Void {
        var cx = _cx;
        var clock = _c.clockMs();
        var halfMs = _c.periodLengthMs();   // Period Length: ET Length in an ET Half
        _drawRing(dc, clock, halfMs);

        if (_pillTop >= 0 && _c.scoreEnabled()) {
            _drawPill(dc, cx - PILL_GAP / 2 - _pillW, Theme.HOME, _c.homeScore());
            _drawPill(dc, cx + PILL_GAP / 2, Theme.AWAY, _c.awayScore());
        }
        var centre = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        if (_periodY >= 0) {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, _periodY, SMALL_FONT,
                Periods.label(_c.getPeriod(), _settings.numPeriods()), centre);
        }
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        // Count down (setting): remaining time before Half Length, with a
        // "▼ left" hint on the (then empty) Stoppage row; from Half Length on
        // the count-up value and "+mm:ss" as usual. The ring is unchanged.
        var down = _settings.clockDown();
        dc.drawText(cx, _clockY, _clockFont, Format.mmss(Format.displayClockMs(clock, halfMs, down)), centre);
        var stop = _c.stoppageMs();
        if (_stopY >= 0 && Format.isCountingDown(clock, halfMs, down)) {
            Renderer.drawCountDownHint(dc, cx, _stopY, SMALL_FONT, Theme.MUTED, _leftText);
        } else if (_stopY >= 0 && stop > 0) {
            dc.setColor(Theme.STOPPAGE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, _stopY, SMALL_FONT, Format.plusMmss(stop), centre);
        }
        if (_distY >= 0) {
            _iconText(dc, _distY, :flag, Theme.MUTED,
                Format.metric(Units.distance(s.distanceM, _distUnits), 2) + " " + _distLabel,
                DIST_FONT, Theme.TEXT);
        }
        // HR: heart + number, zone colour on the heart and an underline.
        var zc = Theme.zoneColor(HrZones.zoneFor(s.hr, _zones));
        var hrText = Format.metric(s.hr, 0);
        var x0 = _iconText(dc, _hrY, :heart, zc, hrText, HR_FONT, Theme.TEXT);
        var tw = dc.getTextWidthInPixels(hrText, HR_FONT);
        dc.setColor(zc, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x0 + ICON + ICON_GAP, _hrBottom + 1, tw, UNDERLINE_H, 1);
    }

    // DIM track, ACCENT progress from 12 o'clock clockwise; all STOPPAGE once
    // the clock reaches Half Length.
    private function _drawRing(dc as Graphics.Dc, clock as Number, halfMs as Number) as Void {
        dc.setPenWidth(RING_PEN);
        if (halfMs > 0 && clock >= halfMs) {
            dc.setColor(Theme.STOPPAGE, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(_cx, _cy, _ringR);
        } else {
            dc.setColor(Theme.DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(_cx, _cy, _ringR);
            var deg = halfMs > 0 ? (clock.toFloat() * 360.0 / halfMs).toNumber() : 0;
            if (deg >= 1) {
                var end = 90 - deg;
                if (end < 0) {
                    end += 360;
                }
                dc.setColor(Theme.ACCENT, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(_cx, _cy, _ringR, Graphics.ARC_CLOCKWISE, 90, end);
            }
        }
        dc.setPenWidth(1);
    }

    private function _drawPill(dc as Graphics.Dc, x as Number, color as Number, v as Number?) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, _pillTop, _pillW, _pillH, _pillH / 2);
        dc.setColor(Theme.onColor(color), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + _pillW / 2, _pillTop + _pillH / 2, PILL_FONT, Format.metric(v, 0),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Icon + text centred as a pair on the screen centre at row centre y.
    // Returns the left x of the pair (the icon's left edge).
    private function _iconText(dc as Graphics.Dc, y as Number, icon as Symbol, iconColor as Number,
            text as String, font as Graphics.FontDefinition, color as Number) as Number {
        var tw = dc.getTextWidthInPixels(text, font);
        var x = _cx - (ICON + ICON_GAP + tw) / 2;
        _icon(dc, icon, x + ICON / 2, y, ICON, iconColor);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + ICON + ICON_GAP, y, font, text,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        return x;
    }

    private function _icon(dc as Graphics.Dc, icon as Symbol, cx as Number, cy as Number,
            size as Number, color as Number) as Void {
        if (icon == :heart) {
            Theme.heart(dc, cx, cy, size, color);
        } else if (icon == :flag) {
            Theme.flag(dc, cx, cy, size, color);
        } else {
            Theme.play(dc, cx, cy, size, color);
        }
    }

    // Lock (TEXT) and crossed pin (MUTED, BAD slash) centred at cy.
    private function _drawIndicators(dc as Graphics.Dc, cy as Number, locked as Boolean,
            noGps as Boolean) as Void {
        var step = IND_ICON + 6;
        var x = _cx - ((locked && noGps) ? step / 2 : 0);
        if (locked) {
            Theme.lock(dc, x, cy, IND_ICON, Theme.TEXT);
            x += step;
        }
        if (noGps) {
            Theme.pin(dc, x, cy, IND_ICON, Theme.MUTED, true, Theme.BG);
        }
    }

    // ---- Page 1 ----------------------------------------------------------------
    private function _drawSecondary(dc as Graphics.Dc, s as MetricsSnapshot) as Void {
        _draw(dc, K_TOD, _timeOfDay(), Renderer.SMALL_LADDER, Theme.MUTED);
        var lr = _rows[K_PLAY_LABEL];
        if (lr != null) {
            var font = Renderer.fitFont(dc, _playLabel, lr, Renderer.SMALL_LADDER);
            var tw = dc.getTextWidthInPixels(_playLabel, font);
            var isz = lr.height < ICON ? lr.height : ICON;
            var x = _cx - (isz + ICON_GAP + tw) / 2;
            var y = lr.y + lr.height / 2;
            Theme.play(dc, x + isz / 2, y, isz - 4, Theme.ACCENT);
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + isz + ICON_GAP, y, font, _playLabel,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        _draw(dc, K_PLAY, Format.mmss(_c.periodPlayingMs()), Renderer.PRIMARY_LADDER, Theme.TEXT);
        // Speed, max speed and calories: MUTED icon + TEXT value + MUTED unit.
        _iconRow(dc, K_SPEED, :speed, Format.metric(Units.speed(s.speedMps, _paceUnits), 1), _speedLabel);
        _iconRow(dc, K_MAX_SPEED, :speed, Format.metric(Units.speed(s.maxSpeedMps, _paceUnits), 1),
            _maxLabel + " " + _speedLabel);
        _iconRow(dc, K_CAL, :flame, Format.metric(s.calories, 0), _kcalLabel);
    }
    // Icon + value + small label in the kind's row; no-op when it was dropped.
    private function _iconRow(dc as Graphics.Dc, kind as Number, sym as Symbol, value as String,
            label as String) as Void {
        var row = _rows[kind];
        if (row != null) {
            Renderer.iconValue(dc, _cx, row.y + row.height / 2, row.maxWidth, sym, Theme.MUTED, value,
                [ICON, Renderer.VALUE_LADDER, Theme.TEXT, label]);
        }
    }

    // Draws text in the kind's row; no-op when the row was dropped.
    private function _draw(dc as Graphics.Dc, kind as Number, text as String,
            ladder as Array<Graphics.FontDefinition>, color as Number) as Void {
        var row = _rows[kind];
        if (row != null) {
            Renderer.drawInRow(dc, row, text, ladder, color);
        }
    }

    // "14:05" (24 h) or "2:05" (12 h, no suffix) from the watch's setting.
    private function _timeOfDay() as String {
        var ct = System.getClockTime();
        var h = ct.hour;
        if (_is24) {
            return h.format("%02d") + ":" + ct.min.format("%02d");
        }
        h = h % 12;
        if (h == 0) {
            h = 12;
        }
        return h.toString() + ":" + ct.min.format("%02d");
    }

    // ---- Layout ----------------------------------------------------------------
    private function _computeLayout(dc as Graphics.Dc) as Void {
        if (_fh.size() != KIND_COUNT) {
            _fh = Renderer.fontHeights(dc, P1_FONTS);
        }
        for (var i = 0; i < KIND_COUNT; i++) {
            _rows[i] = null;
        }
        _layoutScore = _c.scoreEnabled();
        _layoutPrimary(dc);
        _cy1 = _indicatorCy(_fit(dc, P1_ORDER, P1_DROP, new [KIND_COUNT] as Array<Boolean?>));
        _laidOut = true;
    }

    // Page 0: first drop level x clock font x clock offset where every row
    // fits (see header). Falls back to the clock and HR alone at the centre.
    private function _layoutPrimary(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        _cx = w / 2;
        _cy = h / 2;
        var r = (w < h ? w : h) / 2;
        _ringR = r - RING_INSET;
        var base = _layoutScore ? 0 : D_SCORE;
        var maxShift = h / 8;
        for (var li = 0; li < P0_DROP_LEVELS.size(); li++) {
            var drop = P0_DROP_LEVELS[li] | base;
            for (var fi = 0; fi < CLOCK_LADDER.size(); fi++) {
                for (var dy = 0; dy <= maxShift; dy += 2) {
                    if (_place(dc, r - CONTENT_INSET, CLOCK_LADDER[fi], _cy - dy, drop)) {
                        return;
                    }
                }
            }
        }
        // Not reached on the target: clock at the centre, HR below, rest dropped.
        _place(dc, r - CONTENT_INSET, Graphics.FONT_NUMBER_MEDIUM, _cy, 15);
    }

    // Places the page-0 stack with the clock centred at clockCy. Returns true
    // when every row fits inside the content circle of radius rc. The fields
    // are written either way (the last call wins).
    private function _place(dc as Graphics.Dc, rc as Number, clockFont as Graphics.FontDefinition,
            clockCy as Number, drop as Number) as Boolean {
        var ok = true;
        _clockFont = clockFont;
        _clockY = clockCy;
        var fc = dc.getFontHeight(clockFont);
        var tc = fc / NUM_TRIM_DIV;
        var top = clockCy - fc / 2 + tc;
        var bot = clockCy + fc / 2 - tc;
        ok = ok && dc.getTextWidthInPixels("88:88", clockFont) <= _chord(rc, top, bot);
        // Below the clock.
        var fs = dc.getFontHeight(SMALL_FONT);
        var y = bot + 1;
        _stopY = -1;
        if ((drop & D_STOP) == 0) {
            _stopY = y + fs / 2;
            ok = ok && dc.getTextWidthInPixels("+88:88", SMALL_FONT) <= _chord(rc, y, y + fs);
            y += fs;
        }
        _distY = -1;
        if ((drop & D_DIST) == 0) {
            var fd = dc.getFontHeight(DIST_FONT);
            _distY = y + fd / 2;
            ok = ok && ICON + ICON_GAP + dc.getTextWidthInPixels("88.88 " + _distLabel, DIST_FONT)
                <= _chord(rc, y, y + fd);
            y += fd;
        }
        var fhr = dc.getFontHeight(HR_FONT);
        var thr = fhr / NUM_TRIM_DIV;
        _hrY = y + 1 + fhr / 2 - thr;
        _hrBottom = _hrY + fhr / 2 - thr;
        ok = ok && ICON + ICON_GAP + dc.getTextWidthInPixels("888", HR_FONT)
            <= _chord(rc, y + 1, _hrBottom + 1 + UNDERLINE_H);
        // Above the clock.
        y = top - 1;
        _periodY = -1;
        if ((drop & D_PERIOD) == 0) {
            _periodY = y - fs / 2;
            y -= fs;
            ok = ok && dc.getTextWidthInPixels("P8", SMALL_FONT) <= _chord(rc, y, y + fs);
        }
        _pillTop = -1;
        if ((drop & D_SCORE) == 0) {
            _pillH = dc.getFontHeight(PILL_FONT) + PILL_PAD;
            var pb = y - 1;
            var pt = pb - _pillH;
            var cw = _chord(rc, pt, pb);
            var pw = (cw - PILL_GAP) / 2;
            _pillW = pw > PILL_MAX_W ? PILL_MAX_W : pw;
            _pillTop = pt;
            ok = ok && _pillW >= PILL_MIN_W;
            y = pt;
        }
        _indY = y - 2 - IND_ICON / 2;
        ok = ok && 2 * IND_ICON + 6 <= _chord(rc, _indY - IND_ICON / 2, _indY + IND_ICON / 2);
        return ok;
    }

    // Widest centred span for the band [top, bottom] inside a circle of
    // radius rc around the screen centre, minus CHORD_MARGIN each side.
    private function _chord(rc as Number, top as Number, bottom as Number) as Number {
        var dTop = (top - _cy).abs();
        var dBottom = (bottom - _cy).abs();
        var d = dTop > dBottom ? dTop : dBottom;
        if (d >= rc) {
            return 0;
        }
        var c = Math.floor(2.0 * Math.sqrt((rc * rc - d * d).toFloat())).toNumber() - 2 * CHORD_MARGIN;
        return c > 0 ? c : 0;
    }

    // Page 1: fits the rows of `order` (skipping excluded kinds) with
    // Layout.rows, dropping kinds in `drop` order until it fits (Req 3.10).
    // Stores each placed Row in _rows and returns the top y of the first row.
    // If even the never-dropped rows do not fit (not the case on the target),
    // they share the screen height evenly.
    private function _fit(dc as Graphics.Dc, order as Array<Number>, drop as Array<Number>,
            excluded as Array<Boolean?>) as Number {
        var di = 0;
        while (true) {
            var kinds = [] as Array<Number>;
            var heights = [] as Array<Number>;
            for (var i = 0; i < order.size(); i++) {
                var k = order[i];
                if (excluded[k] != true) {
                    kinds.add(k);
                    heights.add(_fh[k]);
                }
            }
            var rows = Renderer.rows(dc, heights);
            if (rows != null) {
                for (var i = 0; i < rows.size(); i++) {
                    _rows[kinds[i]] = rows[i];
                }
                return rows.size() > 0 ? rows[0].y : 0;
            }
            var dropped = false;
            while (di < drop.size() && !dropped) {
                var d = drop[di];
                di++;
                if (excluded[d] != true) {
                    excluded[d] = true;
                    dropped = true;
                }
            }
            if (!dropped) {
                var h = dc.getHeight();
                var n = kinds.size();
                for (var i = 0; i < n; i++) {
                    _rows[kinds[i]] = new Row(i * h / n, h / n, dc.getWidth());
                }
                return 0;
            }
        }
        return 0;
    }

    // Indicator centre above the first row, at least INDICATOR_MIN_CY.
    private function _indicatorCy(top as Number) as Number {
        var cy = top / 2;
        return cy < INDICATOR_MIN_CY ? INDICATOR_MIN_CY : cy;
    }

    private function _str(id as ResourceId) as String {
        return WatchUi.loadResource(id) as String;
    }
}

// Delegate for both Data Pages: all input behaviour comes from
// MatchInputDelegate (button -> pause, or the "Half time?" prompt once the
// half is due; tap halves -> goals on page 0 (+ GOAL flash), hold ->
// Match Menu / unlock, back consumed); this subclass only exposes the view's
// page index so swipes up/down cycle the 2 pages (Req 3.4).
class DataPageDelegate extends MatchInputDelegate {
    private var _view as DataPageView;
    function initialize(controller as MatchController, view as DataPageView,
            onMenu as (Method() as Void)?) {
        MatchInputDelegate.initialize(controller, onMenu);
        _view = view;
    }
    function pageIndex() as Number {
        return _view.getPage();
    }
    function pageCount() as Number {
        return _view.getPageCount();
    }
    function setPage(page as Number) as Void {
        _view.setPage(page);
    }
}
