import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;
// Summary Screen (design: "Views and delegates", SummaryView row; Req 6.1,
// 6.2, 6.3, 6.9, 12.6).
//   Page 0     header: with no Shootout, scoreboard (navy HOME pill, small
//              goal-net icon, red AWAY pill) when this Match tracks score,
//              else ball + "Full time" (both unchanged by extra-time-and-
//              penalties). With a Shootout, ball + Format.scoreLine:
//              "2-2 (4-3 pen)" (score on) or "Pens 4-3" (score off), font
//              from Renderer.SMALL_LADDER within Renderer.chord of the header
//              band (extra-time-and-penalties Req 7.3, 7.4, 7.10).
//              Then seven rows, each icon + value + small MUTED label:
//              play / Playing Time, pause / Sideline, stopwatch / Elapsed,
//              flag / distance, heart / avg/max HR, chevrons / max speed,
//              flame / calories.
//   Page 1..n  one per Period played (controller.periodStats()): header
//              from Renderer.periodName: "1st half" / "2nd half" ("Period n"
//              with more than two), "1st ET half" / "2nd ET half"; the
//              duration in MUTED with "+mm:ss" stoppage in STOPPAGE when > 0,
//              then the Playing Time row and its bar, the Sideline row (pause
//              icon, no bar), the distance row and its bar (each bar compares
//              this Period with the others: BAR_W x BAR_H, centred; DIM track
//              with a 1 px frame, ACCENT fill = value / max over Periods, so
//              the larger Period is full), then avg/max HR and max speed rows.
// Sources: Playing Time total is controller.totalPlayingMs() and Sideline
// total is controller.totalSidelineMs() (the sums of the Period pages, which
// read periodStats()[k].playingMs and periodStats()[k].sidelineMs, so they
// always agree); Elapsed, distance, HR, max speed and
// calories totals are the Session values from controller.snapshot()
// (Activity.Info of the last tick). Every missing value is drawn as "--".
//
// In Summary(STOPPED) the Match Clock keeps running and periodStats() holds
// the live open Period, so values are read on every onUpdate, never cached.
// Rows come from Layout.rows (via Renderer.rows) for the heights below, so
// each has its round-screen chord width; a value steps down to FONT_XTINY
// and then drops its label if the row is still too narrow (Req 6.9). On
// another screen size the lowest rows are dropped until the set fits.
class SummaryView extends WatchUi.View {
    private const ICON = 16;
    private const ROW_H = 24;      // stat row pitch (FONT_TINY glyphs are ~16 px tall)
    private const HEADER_PAD = 4;  // space above the score pills
    private const BAR_H = 6;
    private const BAR_W = 110;     // comparison bar width (max), centred
    private const PILL_W = 56;     // max score pill width
    private const VALUE_LADDER = [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
    private var _controller as MatchController;
    private var _settings as SettingsModel;
    private var _page as Number = 0;
    // Row sets, null until onLayout (or when nothing fits).
    private var _totalRows as Array<Row>? = null;
    private var _periodRows as Array<Row>? = null;
    // Labels, loaded once.
    private var _lFull as String;
    private var _lPlay as String;
    private var _lSide as String;
    private var _lElapsed as String;
    private var _lDist as String;
    private var _lHr as String;
    private var _lMax as String;
    private var _lCal as String;
    // Shootout score line, cached by its inputs (rebuilt only when one of
    // them changes, so onUpdate does not build a String per frame).
    private var _slText as String? = null;
    private var _slHome as Number? = null;
    private var _slAway as Number? = null;
    private var _slPenHome as Number = -1;
    private var _slPenAway as Number = -1;
    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _controller = controller;
        _settings = settings;
        _lFull = WatchUi.loadResource(Rez.Strings.FullTime) as String;
        _lPlay = WatchUi.loadResource(Rez.Strings.SumPlay) as String;
        _lSide = WatchUi.loadResource(Rez.Strings.Sideline) as String;
        _lElapsed = WatchUi.loadResource(Rez.Strings.SumElapsed) as String;
        _lDist = WatchUi.loadResource(Rez.Strings.SumDist) as String;
        _lHr = WatchUi.loadResource(Rez.Strings.SumHr) as String;
        _lMax = WatchUi.loadResource(Rez.Strings.SumMaxSpd) as String;
        _lCal = WatchUi.loadResource(Rez.Strings.SumCal) as String;
    }
    // ---- Paging (driven by SummaryDelegate) ----------------------------------
    function page() as Number {
        return _page;
    }
    function setPage(p as Number) as Void {
        _page = p;
    }
    // 1 totals page + one page per Period played.
    function pageCount() as Number {
        return 1 + _controller.periodStats().size();
    }
    // ---- View lifecycle ------------------------------------------------------
    function onLayout(dc as Graphics.Dc) as Void {
        var t = ROW_H;
        var x = dc.getFontHeight(Graphics.FONT_XTINY);
        var header = dc.getFontHeight(Graphics.FONT_SMALL) + 4 + HEADER_PAD;
        // Header, then Play, Sideline, Elapsed, Dist, HR, Max speed, Calories.
        _totalRows = _fitRows(dc, [header, t, t, t, t, t, t, t] as Array<Number>);
        // Title, duration, Play, bar, Sideline, Dist, bar, HR, Max speed.
        _periodRows = _fitRows(dc, [dc.getFontHeight(Graphics.FONT_SMALL), x, t, BAR_H + 4, t, t, BAR_H + 4, t, t]
            as Array<Number>);
    }
    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var stats = _controller.periodStats();
        var n = 1 + stats.size();
        if (_page >= n || _page < 0) {
            _page = 0;   // defensive: page count never shrinks in Summary
        }
        var units = System.getDeviceSettings();
        if (_page == 0) {
            var rows = _totalRows;
            if (rows != null) {
                _drawTotals(dc, rows, units.distanceUnits, units.paceUnits);
            }
        } else {
            var rows = _periodRows;
            if (rows != null) {
                _drawPeriod(dc, rows, stats, _page - 1, units.distanceUnits, units.paceUnits);
            }
        }
    }
    // ---- Pages ---------------------------------------------------------------
    private function _drawTotals(dc as Graphics.Dc, rows as Array<Row>, distUnits as Number,
            speedUnits as Number) as Void {
        var m = _controller.snapshot();
        _drawHeader(dc, rows[0]);
        var syms = [:play, :pause, :clock, :flag, :heart, :speed, :flame] as Array<Symbol>;
        var colors = [Theme.ACCENT, Theme.MUTED, Theme.MUTED, Theme.MUTED, Theme.BAD, Theme.MUTED, Theme.MUTED]
            as Array<Number>;
        var values = [
            Format.mmss(_controller.totalPlayingMs()),
            Format.mmss(_controller.totalSidelineMs()),
            Format.mmss(_controller.summaryElapsedMs()),
            _distance(m.distanceM, distUnits),
            _hr(m.avgHr, m.maxHr),
            _speed(m.maxSpeedMps, speedUnits),
            Format.metric(m.calories, 0)
        ] as Array<String>;
        var labels = [_lPlay, _lSide, _lElapsed, _lDist, _lHr, _lMax, _lCal] as Array<String>;
        for (var i = 1; i < rows.size() && i <= values.size(); i++) {
            _row(dc, rows[i], syms[i - 1], colors[i - 1], values[i - 1], labels[i - 1]);
        }
    }
    // No Shootout: scoreboard pills (score on) or ball + "Full time", as
    // before extra time existed. Shootout: ball + score line. The pills stay
    // for the no-Shootout case so regulation-only Summaries look exactly as
    // they did; "2-2 (4-3 pen)" does not fit between two pills.
    private function _drawHeader(dc as Graphics.Dc, row as Row) as Void {
        var cx = dc.getWidth() / 2;
        var cy = row.y + row.height / 2;
        var line = _scoreLine();
        if (line != null && _controller.shootout() != null) {
            var top = row.y + HEADER_PAD;
            var bottom = row.y + row.height;
            Renderer.iconValue(dc, cx, top + (bottom - top) / 2, Renderer.chord(dc, top, bottom), :ball,
                Theme.TEXT, line, [row.height - 6, Renderer.SMALL_LADDER, Theme.TEXT, null]);
            return;
        }
        if (!_controller.scoreEnabled()) {
            Renderer.iconValue(dc, cx, cy, row.maxWidth, :ball, Theme.TEXT, _lFull,
                [row.height - 6, Renderer.SMALL_LADDER, Theme.TEXT, null]);
            return;
        }
        var netS = 12;
        var gap = (netS * 3) / 2 + 8;     // net icon width + 4 px each side
        var pw = (row.maxWidth - gap) / 2;
        if (pw > PILL_W) {
            pw = PILL_W;
        }
        var py = row.y + HEADER_PAD;
        var ph = row.height - HEADER_PAD;
        _pill(dc, cx - gap / 2 - pw, py, pw, ph, Theme.HOME, _controller.homeScore());
        _pill(dc, cx + gap / 2, py, pw, ph, Theme.AWAY, _controller.awayScore());
        Theme.net(dc, cx, py + ph / 2, netS, Theme.MUTED, Theme.DIM);
    }
    // Format.scoreLine for this Match: Match score when tracked, Shootout
    // Score when a Shootout was played (a 0-0 Shootout still counts). Cached
    // by its four inputs; -1 stands for "no Shootout" in the cache key.
    private function _scoreLine() as String? {
        var home = _controller.homeScore();
        var away = _controller.awayScore();
        var so = _controller.shootout();
        var ph = so != null ? so.score(true) : -1;
        var pa = so != null ? so.score(false) : -1;
        if (_slText == null || home != _slHome || away != _slAway || ph != _slPenHome || pa != _slPenAway) {
            _slHome = home;
            _slAway = away;
            _slPenHome = ph;
            _slPenAway = pa;
            _slText = Format.scoreLine(home, away, ph >= 0 ? ph : null, pa >= 0 ? pa : null);
        }
        return _slText;
    }
    private function _pill(dc as Graphics.Dc, x as Number, y as Number, w as Number, h as Number,
            color as Number, v as Number?) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, w, h, h / 2);
        dc.setColor(Theme.onColor(color), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + w / 2, y + h / 2, Graphics.FONT_SMALL, Format.metric(v, 0),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
    private function _drawPeriod(dc as Graphics.Dc, rows as Array<Row>, stats as Array<PeriodStats>,
            k as Number, distUnits as Number, speedUnits as Number) as Void {
        var s = stats[k];
        var cx = dc.getWidth() / 2;
        var centre = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var n = rows.size();
        // Header: Period name, then duration (+ stoppage).
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, rows[0].y + rows[0].height / 2, Graphics.FONT_SMALL,
            Renderer.periodName(s.period, _settings.numPeriods()), centre);
        if (n > 1) {
            _drawDuration(dc, cx, rows[1].y + rows[1].height / 2, s);
        }
        // Max over Periods for the comparison bars.
        var maxPlay = 0;
        var maxDist = 0.0;
        for (var i = 0; i < stats.size(); i++) {
            if (stats[i].playingMs > maxPlay) {
                maxPlay = stats[i].playingMs;
            }
            var d = stats[i].distanceM;
            if (d != null && d > maxDist) {
                maxDist = d;
            }
        }
        if (n > 2) {
            _row(dc, rows[2], :play, Theme.ACCENT, Format.mmss(s.playingMs), _lPlay);
        }
        if (n > 3) {
            Renderer.bar(dc, cx, rows[3].y + 2, _barW(rows[3]), BAR_H, s.playingMs, maxPlay);
        }
        if (n > 4) {
            _row(dc, rows[4], :pause, Theme.MUTED, Format.mmss(s.sidelineMs), _lSide);
        }
        if (n > 5) {
            _row(dc, rows[5], :flag, Theme.MUTED, _distance(s.distanceM, distUnits), _lDist);
        }
        if (n > 6) {
            Renderer.bar(dc, cx, rows[6].y + 2, _barW(rows[6]), BAR_H, s.distanceM, maxDist);
        }
        if (n > 7) {
            _row(dc, rows[7], :heart, Theme.BAD, _hr(s.avgHr, s.maxHr), _lHr);
        }
        if (n > 8) {
            _row(dc, rows[8], :speed, Theme.MUTED, _speed(s.maxSpeedMps, speedUnits), _lMax);
        }
    }
    // Comparison bar width: BAR_W, or the row's chord if narrower.
    private function _barW(row as Row) as Number {
        return row.maxWidth < BAR_W ? row.maxWidth : BAR_W;
    }
    // "45:00" (MUTED) and "  +2:13" (STOPPAGE, only when > 0), centred together.
    private function _drawDuration(dc as Graphics.Dc, cx as Number, y as Number, s as PeriodStats) as Void {
        var font = Graphics.FONT_XTINY;
        var vc = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var dur = Format.mmss(s.durationMs);
        var stop = s.stoppageMs > 0 ? "  " + Format.plusMmss(s.stoppageMs) : "";
        var dw = dc.getTextWidthInPixels(dur, font);
        var sw = stop.length() > 0 ? dc.getTextWidthInPixels(stop, font) : 0;
        var x = cx - (dw + sw) / 2;
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, dur, vc);
        if (sw > 0) {
            dc.setColor(Theme.STOPPAGE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + dw, y, font, stop, vc);
        }
    }
    // One stat row: icon + value (TEXT) + small label, centred in the row.
    private function _row(dc as Graphics.Dc, row as Row, sym as Symbol, iconColor as Number,
            value as String, label as String) as Void {
        Renderer.iconValue(dc, dc.getWidth() / 2, row.y + row.height / 2, row.maxWidth, sym, iconColor,
            value, [ICON, VALUE_LADDER, Theme.TEXT, label]);
    }
    // ---- Values --------------------------------------------------------------
    // "1.23 km" / "0.77 mi"; "--" (no unit) when missing.
    private function _distance(m as Float?, units as Number) as String {
        var v = Units.distance(m, units);
        if (v == null) {
            return Format.NO_VALUE;
        }
        return Format.metric(v, 2) + (units == System.UNIT_STATUTE ? " mi" : " km");
    }
    // "25.3 km/h" / "15.7 mph"; "--" (no unit) when missing.
    private function _speed(mps as Float?, units as Number) as String {
        var v = Units.speed(mps, units);
        if (v == null) {
            return Format.NO_VALUE;
        }
        return Format.metric(v, 1) + (units == System.UNIT_STATUTE ? " mph" : " km/h");
    }
    // "avg/max", each side "--" when missing.
    private function _hr(avg as Number?, max as Number?) as String {
        return Format.metric(avg, 0) + "/" + Format.metric(max, 0);
    }
    // Rows for the given heights. If they do not fit (another screen), drop
    // the lowest rows until they do; the caller draws only the rows it gets.
    private function _fitRows(dc as Graphics.Dc, heights as Array<Number>) as Array<Row>? {
        for (var k = heights.size(); k > 0; k--) {
            var r = Renderer.rows(dc, heights.slice(0, k));
            if (r != null) {
                return r;
            }
        }
        return null;
    }
}
// Summary input (design: SummaryView row). Swipe up/down pages through the
// totals and Period pages (cyclic, via the base and InputPolicy). Button ->
// controller.onButton(), which in Summary leaves to the Save Menu per the
// state machine; back -> onSummaryDone(). Taps are swallowed by the base
// (InputPolicy returns NONE in Summary). No hold menu (onMenu is null). Lock
// is cleared on entering Summary, so the lock gates do not apply here.
class SummaryDelegate extends MatchInputDelegate {
    private var _view as SummaryView;

    function initialize(controller as MatchController, view as SummaryView) {
        MatchInputDelegate.initialize(controller, null);
        _view = view;
    }

    function pageIndex() as Number {
        return _view.page();
    }

    function pageCount() as Number {
        return _view.pageCount();
    }

    function setPage(page as Number) as Void {
        _view.setPage(page);
    }

    function onBackDefault() as Boolean {
        _controller.onSummaryDone();
        return true;
    }
}
