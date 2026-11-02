import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
// Shootout Screen (design: "UI components", ShootoutView; Req 5.1, 5.3,
// 5.10, 6.2, 6.3, 10.2, 12.1). Four tap areas, the same integer split
// InputPolicy.onTap uses, whatever is drawn there:
//   top-left  (x <  w/2, y <  h/2)  scored home Kick
//   top-right (x >= w/2, y <  h/2)  scored away Kick
//   bottom-left  (x <  w/2, y >= h/2)  missed home Kick
//   bottom-right (x >= w/2, y >= h/2)  missed away Kick
// Rows, top to bottom (y values for the 240x240 vivoactive3m, nominal font
// heights XTINY 16, TINY 22, NUMBER_MILD 29; all computed in onLayout):
//   12   lock indicator (Renderer.drawIndicators), only when locked
//   30   "PENALTIES" (XTINY, TEXT), spans both quadrants
//   48   Match score "2-2" (XTINY, MUTED), only when scoreEnabled (Req 10.2)
//   ---- DIM vertical divider at x = w/2 from y 60 to 192 (mirror of the
//        Match score row), broken around the
//        Shootout Score (102..138)
//   81   [Home tick] | [Away tick], label + drawn tick in HOME / AWAY,
//        each centred in its quadrant's half of the chord, DIV_GAP clear of
//        the divider; one font for all four labels from [TINY, XTINY]
//   120  Shootout Score: home digits (HOME), drawn dash (TEXT), away digits
//        (AWAY), FONT_NUMBER_MILD, centred on (w/2, h/2), straddling both
//        dividers
//   ==== DIM horizontal divider at y = h/2, full chord, broken around the
//        Shootout Score
//   147  Kick marks, last 5 per team, oldest first: scored = filled dot in
//        the team colour, missed = MUTED ring with a cross; "+k" (MUTED,
//        XTINY) before them when k older Kicks are hidden (Req 5.1)
//   172  [Home cross] | [Away cross], label + drawn cross, centred between
//        the marks and the divider bottom
// There is no "Press to finish" hint: the button opens "End shootout?" at
// any time, and the decided banner (Toast.decidedIfDue) shows that the
// Shootout is decided (Req 6.2, 6.3).
// Palette colours only (Req 12.1). No per-frame allocation: the label font,
// positions and widths are fixed in onLayout, the digit, Match score and
// "+k" strings are cached by their values. The dash between the digits is a
// filled rectangle, so the number font needs no "-" glyph.
// The lock indicator is the only lock cue (Req 5.10); taps are ignored by
// the controller and InputPolicy while locked.
// onUpdate ends with Toast.decidedIfDue (decided banner, once per
// decidedCount() change); input is ShootoutDelegate (InputDelegates.mc).
class ShootoutView extends WatchUi.View {
    private const INDICATOR_CY = 12;
    private const DIV_GAP = 6;       // px between a divider and anything drawn beside it
    private const ROW_GAP = 4;       // px between stacked rows
    private const LABEL_MARK = 14;   // px, tick / cross size next to a quadrant label
    private const MARK_GAP = 4;      // px between a label and its tick / cross
    private const MARK = 10;         // px, Kick mark diameter
    private const PITCH = 14;        // px, Kick mark spacing
    private const MISS_CROSS = 6;    // px, cross inside a missed Kick ring
    private const PLUS_GAP = 4;      // px between "+k" and the first mark
    private const SHOWN = 5;         // Kick marks per team
    private const DASH_W = 10;       // px, dash between the Shootout Score digits
    private const DASH_H = 3;
    private const SCORE_GAP = 6;     // px between the dash and each team's digits
    private const SMALL = Graphics.FONT_XTINY;
    private const SCORE_FONT = Graphics.FONT_NUMBER_MILD;
    private const LABEL_LADDER = [Graphics.FONT_TINY, Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>;
    private var _controller as MatchController;
    private var _titleText as String;
    private var _homeText as String;
    private var _awayText as String;
    // Cached value strings; key -1 = not built yet.
    private var _matchText as String = "";
    private var _matchHome as Number = -1;
    private var _matchAway as Number = -1;
    private var _homeDigits as String = "0";
    private var _homeDigitsKey as Number = 0;
    private var _awayDigits as String = "0";
    private var _awayDigitsKey as Number = 0;
    private var _homePlus as String = "";
    private var _homePlusKey as Number = -1;
    private var _awayPlus as String = "";
    private var _awayPlusKey as Number = -1;
    // Rows, widths and fonts, computed in onLayout.
    private var _titleY as Number = 30;
    private var _matchY as Number = 48;
    private var _divTop as Number = 60;
    private var _scoreTop as Number = 102;   // vertical divider break, top
    private var _scoreBot as Number = 138;   // vertical divider break, bottom
    private var _divBot as Number = 192;
    private var _labelTopY as Number = 81;
    private var _labelBotY as Number = 172;
    private var _markY as Number = 147;
    private var _labelTopW as Number = 0;    // per-quadrant max label group width, top row
    private var _labelBotW as Number = 0;    // same, bottom row
    private var _labelFont as Graphics.FontDefinition = Graphics.FONT_TINY;
    private var _homeTextW as Number = 0;
    private var _awayTextW as Number = 0;
    private var _markW as Number = 0;        // per-quadrant max Kick mark group width
    private var _scoreHalfW as Number = 0;   // half-width of the Shootout Score group
    private var _hLineW as Number = 0;       // chord at h/2

    // settings is unused; kept so ViewRouter builds every Match view the same way.
    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _controller = controller;
        _titleText = WatchUi.loadResource(Rez.Strings.PenaltiesTitle) as String;
        _homeText = WatchUi.loadResource(Rez.Strings.Home) as String;
        _awayText = WatchUi.loadResource(Rez.Strings.Away) as String;
    }

    function onLayout(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var mid = h / 2;   // integer, same as InputPolicy.onTap
        var sh = dc.getFontHeight(SMALL);
        var nh = dc.getFontHeight(SCORE_FONT);
        var lh = dc.getFontHeight(LABEL_LADDER[0]);
        if (lh < LABEL_MARK) {
            lh = LABEL_MARK;
        }
        // Header: title, Match score row, then the top of the vertical divider.
        _titleY = INDICATOR_CY + 18;
        _matchY = _titleY + sh + ROW_GAP / 2;
        _divTop = _matchY + sh / 2 + ROW_GAP;
        // Shootout Score band around h/2; the dividers break around it.
        _scoreTop = mid - nh / 2 - ROW_GAP;
        _scoreBot = mid + nh / 2 + ROW_GAP;
        _scoreHalfW = DASH_W / 2 + SCORE_GAP + dc.getTextWidthInPixels("88", SCORE_FONT);
        _hLineW = Renderer.chord(dc, mid, mid);
        // Divider bottom: mirror of the Match score row (h - _matchY), so the
        // bottom half has the whole band below the score for marks and labels.
        _divBot = h - _matchY;
        // Top labels centred between the divider top and the score; Kick
        // marks a row gap below the score; bottom labels centred between the
        // marks and the divider bottom.
        _labelTopY = (_divTop + _scoreTop) / 2;
        _markY = _scoreBot + ROW_GAP + MARK / 2;
        _labelBotY = (_markY + MARK / 2 + _divBot) / 2;
        if (_labelBotY < _markY + MARK / 2 + lh / 2) {
            _labelBotY = _markY + MARK / 2 + lh / 2;   // never over the marks on small screens
        }
        _labelTopW = Renderer.chord(dc, _labelTopY - lh / 2, _labelTopY + lh / 2) / 2 - DIV_GAP;
        _labelBotW = Renderer.chord(dc, _labelBotY - lh / 2, _labelBotY + lh / 2) / 2 - DIV_GAP;
        _markW = Renderer.chord(dc, _markY - MARK / 2, _markY + MARK / 2) / 2 - DIV_GAP;
        // One label font for all four quadrants: the largest that fits the
        // wider label in the narrower row.
        var maxW = _labelTopW < _labelBotW ? _labelTopW : _labelBotW;
        var n = LABEL_LADDER.size();
        _labelFont = LABEL_LADDER[n - 1];
        for (var i = 0; i < n; i++) {
            var f = LABEL_LADDER[i];
            var tw = dc.getTextWidthInPixels(_homeText, f);
            var aw = dc.getTextWidthInPixels(_awayText, f);
            if ((tw > aw ? tw : aw) + MARK_GAP + LABEL_MARK <= maxW) {
                _labelFont = f;
                break;
            }
        }
        _homeTextW = dc.getTextWidthInPixels(_homeText, _labelFont);
        _awayTextW = dc.getTextWidthInPixels(_awayText, _labelFont);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;    // integer, same as InputPolicy.onTap
        var mid = h / 2;
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var c = _controller;
        var sh = c.shootout();
        var centre = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        // Header.
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _titleY, SMALL, _titleText, centre);
        _drawMatchScore(dc, cx);
        // Dividers, broken around the Shootout Score.
        dc.setColor(Theme.DIM, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx, _divTop, cx, _scoreTop);
        dc.drawLine(cx, _scoreBot, cx, _divBot);
        var gapX = _scoreHalfW + DIV_GAP;
        if (_hLineW / 2 > gapX) {
            dc.drawLine(cx - _hLineW / 2, mid, cx - gapX, mid);
            dc.drawLine(cx + gapX, mid, cx + _hLineW / 2, mid);
        }
        dc.setPenWidth(1);
        // Quadrant labels: scored on top, missed below.
        var lx = cx - DIV_GAP - _labelTopW / 2;
        var rx = cx + DIV_GAP + _labelTopW / 2;
        _drawLabel(dc, lx, _labelTopY, _homeText, _homeTextW, Theme.HOME, true);
        _drawLabel(dc, rx, _labelTopY, _awayText, _awayTextW, Theme.AWAY, true);
        lx = cx - DIV_GAP - _labelBotW / 2;
        rx = cx + DIV_GAP + _labelBotW / 2;
        _drawLabel(dc, lx, _labelBotY, _homeText, _homeTextW, Theme.HOME, false);
        _drawLabel(dc, rx, _labelBotY, _awayText, _awayTextW, Theme.AWAY, false);
        // Shootout Score and Kick marks.
        _drawShootoutScore(dc, cx, mid, sh);
        if (sh != null) {
            _drawMarks(dc, cx - DIV_GAP - _markW / 2, sh, true);
            _drawMarks(dc, cx + DIV_GAP + _markW / 2, sh, false);
        }
        Renderer.drawIndicators(dc, INDICATOR_CY, c.isLocked(), false);
        Toast.decidedIfDue(c);
    }

    // Match score "2-2" in MUTED on its row; nothing when score tracking is
    // off for this Match (Req 10.2). Rebuilt only when a score changed.
    private function _drawMatchScore(dc as Graphics.Dc, cx as Number) as Void {
        var c = _controller;
        if (!c.scoreEnabled()) {
            return;
        }
        var home = c.homeScore();
        var away = c.awayScore();
        if (home == null || away == null) {
            return;
        }
        if (home != _matchHome || away != _matchAway) {
            _matchHome = home;
            _matchAway = away;
            _matchText = home.toString() + "-" + away.toString();
        }
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _matchY, SMALL, _matchText, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Label + drawn tick (scored) or cross (missed), both in the team
    // colour, centred as one group on (qx, y) (Req 5.3).
    private function _drawLabel(dc as Graphics.Dc, qx as Number, y as Number, text as String,
            textW as Number, color as Number, scored as Boolean) as Void {
        var x = qx - (textW + MARK_GAP + LABEL_MARK) / 2;
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, _labelFont, text, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        var mx = x + textW + MARK_GAP + LABEL_MARK / 2;
        if (scored) {
            Renderer.tick(dc, mx, y, LABEL_MARK, color);
        } else {
            Renderer.cross(dc, mx, y, LABEL_MARK, color);
        }
    }

    // Home digits (HOME, right-aligned), dash (TEXT), away digits (AWAY,
    // left-aligned), centred on (cx, mid). 0-0 before the first Kick.
    private function _drawShootoutScore(dc as Graphics.Dc, cx as Number, mid as Number, sh as Shootout?) as Void {
        var home = sh != null ? sh.score(true) : 0;
        var away = sh != null ? sh.score(false) : 0;
        if (home != _homeDigitsKey) {
            _homeDigitsKey = home;
            _homeDigits = home.toString();
        }
        if (away != _awayDigitsKey) {
            _awayDigitsKey = away;
            _awayDigits = away.toString();
        }
        var vc = Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Theme.HOME, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - DASH_W / 2 - SCORE_GAP, mid, SCORE_FONT, _homeDigits, Graphics.TEXT_JUSTIFY_RIGHT | vc);
        dc.setColor(Theme.AWAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + DASH_W / 2 + SCORE_GAP, mid, SCORE_FONT, _awayDigits, Graphics.TEXT_JUSTIFY_LEFT | vc);
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(cx - DASH_W / 2, mid - DASH_H / 2, DASH_W, DASH_H);
    }

    // The team's last SHOWN Kicks, oldest first, centred as one group on
    // (qx, _markY), with "+k" before them when k older Kicks are hidden.
    private function _drawMarks(dc as Graphics.Dc, qx as Number, sh as Shootout, home as Boolean) as Void {
        var n = sh.kicks(home);
        if (n == 0) {
            return;
        }
        var shown = n > SHOWN ? SHOWN : n;
        var older = n - shown;
        var plus = older > 0 ? _plusText(home, older) : null;
        var plusW = plus != null ? dc.getTextWidthInPixels(plus, SMALL) + PLUS_GAP : 0;
        // Tighten the pitch (down to 2 px between dots) when "+k" and the
        // marks would not fit the quadrant's chord (small screens, k >= 10).
        var pitch = PITCH;
        if (shown > 1 && plusW + (shown - 1) * pitch + MARK > _markW) {
            pitch = (_markW - plusW - MARK) / (shown - 1);
            if (pitch < MARK + 2) {
                pitch = MARK + 2;
            }
        }
        var x = qx - (plusW + (shown - 1) * pitch + MARK) / 2;
        var y = _markY;
        if (plus != null) {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, SMALL, plus, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        var color = home ? Theme.HOME : Theme.AWAY;
        var mx = x + plusW + MARK / 2;
        for (var j = 0; j < shown; j++) {
            if (sh.kickAt(home, older + j)) {
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(mx, y, MARK / 2);
            } else {
                dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(2);
                dc.drawCircle(mx, y, MARK / 2 - 1);
                dc.setPenWidth(1);
                Theme.cross(dc, mx, y, MISS_CROSS, Theme.MUTED);
            }
            mx += pitch;
        }
    }

    // "+k" for the team, rebuilt only when k changed.
    private function _plusText(home as Boolean, k as Number) as String {
        if (home) {
            if (k != _homePlusKey) {
                _homePlusKey = k;
                _homePlus = "+" + k.toString();
            }
            return _homePlus;
        }
        if (k != _awayPlusKey) {
            _awayPlusKey = k;
            _awayPlus = "+" + k.toString();
        }
        return _awayPlus;
    }
}
