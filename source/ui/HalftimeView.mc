import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;
// Break screen for all four Periods.BreakKind values (design: "UI
// components", HalftimeView; Req 1.6, 2.1, 2.4, 4.5, 11.4). Shown in
// HALFTIME (HALF TIME, EXTRA TIME, ET HALF TIME) and in FULL_TIME.
// Top to bottom (y given for the 240 px screen, scaled by h elsewhere):
//   - thin ACCENT ring around the edge (decoration, full circle)
//   - whistle + Renderer.breakTitle(kind) in MUTED (y 40)
//   - the halftime duration (now - halftime start), large, TEXT (y 96)
//   - two columns: flag + distance | play + Playing Time (y 142)
//   - two columns: heart + average HR | pause + Sideline time of the
//     completed Period (y 168); the HR column only when the Period has an
//     average HR, the Sideline column always ("0:00" with no Sideline) and
//     not re-centred, so it stays under Playing Time
//   - bottom hint: ACCENT play icon + "Press for 2nd half" (the next
//     Period's name: "Press for Period 3" with more than 2, "Press for 1st
//     ET half" in the ET Break), XTINY TEXT (y 198)
// FULL TIME Break (BREAK_FULL_TIME): only the title, the Match score
// ("2-2", only when scoreEnabled(), TEXT, at the duration row) and the hint
// "Press for options". The duration and Period stats rows are not drawn.
// The title and hint are cached by (kind, Period, Number of Periods) and the
// score text by (home, away), so a frame allocates nothing when they do not
// change.
// The pitch motif and the completed Period's label were dropped to make room
// for the hint; the hint has priority over the avg HR / Sideline row (the
// whole row is skipped if the two would overlap).
// The completed Period is the last record of controller.periodStats(); no
// Period is open in Halftime, so that is the Period just closed.
//
// Input: plain MatchInputDelegate (no subclass). Button -> next Period (even
// when locked), taps ignored, hold -> Match Menu callback (End Match,
// Settings, Lock) or unlock, back -> consumed.
class HalftimeView extends WatchUi.View {
    private const INDICATOR_CY = 12;
    private const RING_PEN = 2;
    private const ICON = 16;
    private const STAT_LADDER = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY]
        as Array<Graphics.FontDefinition>;
    private const TITLE_LADDER = [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
    private var _controller as MatchController;
    private const SCORE_LADDER = [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL]
        as Array<Graphics.FontDefinition>;
    private var _titleText as String = "";
    private var _hintText as String = "";
    // Cache keys for _titleText / _hintText; -1 = not built yet.
    private var _cacheKind as Number = -1;
    private var _cachePeriod as Number = -1;
    private var _cacheN as Number = -1;
    private var _scoreText as String = "";
    private var _scoreHome as Number = -1;
    private var _scoreAway as Number = -1;
    private var _avgText as String;
    // Row centres (px), computed in onLayout.
    private var _titleY as Number = 40;
    private var _timerY as Number = 96;
    private var _colsY as Number = 142;
    private var _hrY as Number = 168;
    private var _hintY as Number = 198;
    private var _hintFmt as String;
    // settings is unused (Number of Periods comes from the controller); kept
    // so ViewRouter's construction stays unchanged.
    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _controller = controller;
        _avgText = WatchUi.loadResource(Rez.Strings.AvgLabel) as String;
        _hintFmt = WatchUi.loadResource(Rez.Strings.NextPeriodHint) as String;
    }
    function onLayout(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        _titleY = (h * 40) / 240;
        _timerY = (h * 96) / 240;
        _colsY = (h * 142) / 240;
        _hrY = (h * 168) / 240;
        _hintY = (h * 198) / 240;
    }
    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var c = _controller;
        var centre = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        // Decoration: thin ACCENT ring at the edge.
        dc.setColor(Theme.ACCENT, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(RING_PEN);
        dc.drawCircle(cx, h / 2, (w < h ? w : h) / 2 - RING_PEN);
        dc.setPenWidth(1);
        var kind = c.breakKind();
        _refreshText(kind, c.getPeriod(), c.numPeriods());
        // Title.
        Renderer.iconValue(dc, cx, _titleY, Renderer.chord(dc, _titleY - 11, _titleY + 11), :whistle,
            Theme.MUTED, _titleText, [ICON, TITLE_LADDER, Theme.MUTED, null]);
        var hintFh = dc.getFontHeight(Graphics.FONT_XTINY);
        if (kind == Periods.BREAK_FULL_TIME) {
            _drawScore(dc, cx);
            _drawHint(dc, cx, hintFh);
            Renderer.drawIndicators(dc, INDICATOR_CY, c.isLocked(), false);
            return;
        }
        // Break duration, the largest font that fits its band.
        var duration = Format.mmss(c.halftimeMs());
        var font = Graphics.FONT_NUMBER_HOT;
        var fh = dc.getFontHeight(font);
        if (dc.getTextWidthInPixels(duration, font) > Renderer.chord(dc, _timerY - fh / 2, _timerY + fh / 2)) {
            font = Graphics.FONT_NUMBER_MEDIUM;
        }
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _timerY, font, duration, centre);
        // Completed Period.
        var stats = c.periodStats();
        var last = stats.size() > 0 ? stats[stats.size() - 1] : null;
        var dist = Format.NO_VALUE;
        var played = Format.NO_VALUE;
        var side = Format.NO_VALUE;
        if (last != null) {
            dist = _distanceText(last.distanceM);
            played = Format.mmss(last.playingMs);
            side = Format.mmss(last.sidelineMs);
        }
        var colW = Renderer.chord(dc, _colsY - 11, _colsY + 11) / 2;
        Renderer.iconValue(dc, cx - colW / 2, _colsY, colW - 4, :flag, Theme.MUTED, dist,
            [ICON, STAT_LADDER, Theme.TEXT, null]);
        Renderer.iconValue(dc, cx + colW / 2, _colsY, colW - 4, :play, Theme.ACCENT, played,
            [ICON, STAT_LADDER, Theme.TEXT, null]);
        // Bottom hint: what the button does next.
        _drawHint(dc, cx, hintFh);
        if (last != null && _hrY + 11 <= _hintY - hintFh / 2) {
            var colW2 = Renderer.chord(dc, _hrY - 11, _hrY + 11) / 2;
            if (last.avgHr != null) {
                Renderer.iconValue(dc, cx - colW2 / 2, _hrY, colW2 - 4, :heart, Theme.BAD,
                    Format.metric(last.avgHr, 0), [ICON, STAT_LADDER, Theme.TEXT, _avgText]);
            }
            Renderer.iconValue(dc, cx + colW2 / 2, _hrY, colW2 - 4, :pause, Theme.MUTED, side,
                [ICON, STAT_LADDER, Theme.TEXT, null]);
        }
        Renderer.drawIndicators(dc, INDICATOR_CY, c.isLocked(), false);
    }
    // Rebuilds the title and hint only when the Break kind, Period or Number
    // of Periods changed since the last frame.
    private function _refreshText(kind as Periods.BreakKind, p as Number, n as Number) as Void {
        if (kind == _cacheKind && p == _cachePeriod && n == _cacheN) {
            return;
        }
        _cacheKind = kind;
        _cachePeriod = p;
        _cacheN = n;
        _titleText = Renderer.breakTitle(kind);
        _hintText = kind == Periods.BREAK_FULL_TIME
            ? WatchUi.loadResource(Rez.Strings.OptionsHint) as String
            : Lang.format(_hintFmt, [Renderer.periodName(p + 1, n)]);
    }
    // ACCENT play icon + hint, XTINY TEXT, at the hint row.
    private function _drawHint(dc as Graphics.Dc, cx as Number, hintFh as Number) as Void {
        Renderer.iconValue(dc, cx, _hintY, Renderer.chord(dc, _hintY - hintFh / 2, _hintY + hintFh / 2), :play,
            Theme.ACCENT, _hintText, [12, [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>, Theme.TEXT, null]);
    }
    // FULL TIME only: the Match score "2-2" centred on the duration row, the
    // largest SCORE_LADDER font that fits the chord. Nothing when score
    // tracking is off for this Match.
    private function _drawScore(dc as Graphics.Dc, cx as Number) as Void {
        var c = _controller;
        if (!c.scoreEnabled()) {
            return;
        }
        var home = c.homeScore();
        var away = c.awayScore();
        if (home == null || away == null) {
            return;
        }
        if (home != _scoreHome || away != _scoreAway) {
            _scoreHome = home;
            _scoreAway = away;
            _scoreText = home.toString() + "-" + away.toString();
        }
        var font = SCORE_LADDER[SCORE_LADDER.size() - 1];
        for (var i = 0; i < SCORE_LADDER.size(); i++) {
            var fh = dc.getFontHeight(SCORE_LADDER[i]);
            if (dc.getTextWidthInPixels(_scoreText, SCORE_LADDER[i])
                    <= Renderer.chord(dc, _timerY - fh / 2, _timerY + fh / 2)) {
                font = SCORE_LADDER[i];
                break;
            }
        }
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _timerY, font, _scoreText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
    // "3.21 km" / "1.99 mi" in the device's distance units; "--" when null.
    private function _distanceText(m as Float?) as String {
        var units = System.getDeviceSettings().distanceUnits;
        var v = Units.distance(m, units);
        if (v == null) {
            return Format.NO_VALUE;
        }
        return Format.metric(v, 2) + (units == System.UNIT_STATUTE ? " mi" : " km");
    }
}
