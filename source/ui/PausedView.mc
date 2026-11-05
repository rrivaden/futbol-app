import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;
// Paused Screen, titled "Sideline" (design: "Views and delegates", PausedView
// row; Req 2.4, 2.5; bugfix spec match-clock-and-labels-fix 2.7; bugfix spec
// in-match-focus-loss-hardening 2.14). The MatchState is still PAUSED; only
// the wording changed. Rows, quadrants and actions are unchanged. Three tap
// areas, the same integer split InputPolicy.onTap uses:
//   top-left  (x <  w/2, y <  h/2)  Resume
//   top-right (x >= w/2, y <  h/2)  Stop  -> Summary(STOPPED)
//   bottom    (y >= h/2, any x)     End half -> PausedEndHalf confirmation
// Rows, top to bottom (y values for the 240x240 vivoactive3m):
//   ~12  lock indicator (Renderer.drawIndicators)
//   ~30  "Sideline" (XTINY, MUTED), spans both quadrants
//   ~51  Period row (XTINY): "1H  ▼ left" while counting down, or "2H  +1:12"
//        with Stoppage in STOPPAGE when > 0
//   ---- DIM vertical divider at x = w/2, from below the Period row to h/2
//   ~90  [ACCENT play  Resume] | [BAD square  Stop], each centred in its
//        quadrant's half of the chord, DIV_GAP clear of the divider
//   ==== DIM horizontal divider at y = h/2, full chord, unbroken
//   ~138 [STOPPAGE whistle  End 1st half], the largest text on the screen
//   ~179 Match Clock in MUTED (dimmed: clearly not running), part of the End
//        half tap area (Format.displayClockMs)
// The Period's Playing Time is not shown here (it is on Halftime and Summary).
// No half tints: plain black keeps the MIP screen calm.
//
// onLayout fits the bottom rows inside the circle: the clock steps down from
// FONT_NUMBER_MEDIUM to FONT_NUMBER_MILD when its band's chord is too narrow.
// The action and End half labels step down their ladders at draw time
// (Renderer.iconValue). The End half label is built in onUpdate, since the
// Period and Number of Periods can change while paused.
//
// Overlay: onUpdate ends with Toast.halfTimeIfDue, which pushes the
// end-of-half banner once per end-of-half alert (contract in the Toast.mc header).
//
// Input: plain MatchInputDelegate (no subclass). Button -> resume (even when
// locked), taps -> Resume / Stop / End half (ignored when locked), hold ->
// Match Menu callback or unlock, back -> consumed.
class PausedView extends WatchUi.View {
    private const DOWN_GAP = 8;      // px between the Period label and the count-down hint
    private const DIV_GAP = 6;       // px between the vertical divider and an action group
    private const ROW_GAP = 4;       // px between stacked rows
    private const ACTION_ICON = 22;  // px, play / stop icon height
    private const END_ICON = 26;     // px, whistle icon height
    private const INDICATOR_CY = 12;
    private const SMALL = Graphics.FONT_XTINY;
    private const CLOCK_LADDER = [Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD]
        as Array<Graphics.FontDefinition>;
    private const ACTION_LADDER = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY]
        as Array<Graphics.FontDefinition>;
    private const END_LADDER = [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_TINY]
        as Array<Graphics.FontDefinition>;
    private var _controller as MatchController;
    private var _settings as SettingsModel;
    private var _titleText as String;
    private var _resumeText as String;
    private var _stopText as String;
    private var _leftText as String;   // count-down hint ("left"), loaded once
    // Row centres, widths and fonts, computed in onLayout.
    private var _titleY as Number = 0;
    private var _periodY as Number = 0;
    private var _divTop as Number = 0;
    private var _actionY as Number = 0;
    private var _actionW as Number = 0;   // per-quadrant max group width
    private var _endHalfY as Number = 0;
    private var _endHalfW as Number = 0;
    private var _clockY as Number = 0;
    private var _clockFont as Graphics.FontDefinition = Graphics.FONT_NUMBER_MEDIUM;
    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _controller = controller;
        _settings = settings;
        _titleText = WatchUi.loadResource(Rez.Strings.Sideline) as String;
        _resumeText = WatchUi.loadResource(Rez.Strings.Resume) as String;
        _stopText = WatchUi.loadResource(Rez.Strings.Stop) as String;
        _leftText = WatchUi.loadResource(Rez.Strings.ClockLeft) as String;
    }
    function onLayout(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var mid = h / 2;   // integer, same as InputPolicy.onTap
        var sh = dc.getFontHeight(SMALL);
        // Top half: title, Period row, then the action row centred in the
        // space left between the Period row and h/2.
        _titleY = INDICATOR_CY + 18;
        _periodY = _titleY + sh / 2 + ROW_GAP / 2 + sh / 2;
        _divTop = _periodY + sh / 2 + ROW_GAP;
        _actionY = (_divTop + mid) / 2;
        var ah = dc.getFontHeight(ACTION_LADDER[0]);
        if (ah < ACTION_ICON) {
            ah = ACTION_ICON;
        }
        _actionW = Renderer.chord(dc, _actionY - ah / 2, _actionY + ah / 2) / 2 - DIV_GAP;
        // Bottom half: End half row just below h/2, the clock below it.
        var eh = dc.getFontHeight(END_LADDER[0]);
        if (eh < END_ICON) {
            eh = END_ICON;
        }
        _endHalfY = mid + ROW_GAP + eh / 2;
        _endHalfW = Renderer.chord(dc, _endHalfY - eh / 2, _endHalfY + eh / 2);
        var top = _endHalfY + eh / 2;
        var sample = "88:88";
        var n = CLOCK_LADDER.size();
        for (var i = 0; i < n; i++) {
            _clockFont = CLOCK_LADDER[i];
            var ch = dc.getFontHeight(_clockFont);
            _clockY = top + ch / 2;
            if (dc.getTextWidthInPixels(sample, _clockFont) <= Renderer.chord(dc, top, top + ch)) {
                break;
            }
        }
    }
    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;    // integer, same as InputPolicy.onTap
        var mid = h / 2;
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var c = _controller;
        var halfMs = c.periodLengthMs();   // Period Length: ET Length in an ET Half
        var centre = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        // Header.
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _titleY, SMALL, _titleText, centre);
        _drawPeriod(dc, cx, c);
        // Top half: Resume (left quadrant) and Stop (right quadrant).
        // One font for both labels (the largest that fits the wider one), so
        // the two quadrants read as a pair.
        var aw = _actionW;
        var wider = dc.getTextWidthInPixels(_resumeText, ACTION_LADDER[0])
            >= dc.getTextWidthInPixels(_stopText, ACTION_LADDER[0]) ? _resumeText : _stopText;
        var af = ACTION_LADDER[ACTION_LADDER.size() - 1];
        for (var i = 0; i < ACTION_LADDER.size(); i++) {
            if (ACTION_ICON + 4 + dc.getTextWidthInPixels(wider, ACTION_LADDER[i]) <= aw) {
                af = ACTION_LADDER[i];
                break;
            }
        }
        var aStyle = [ACTION_ICON, [af], Theme.TEXT, null];
        Renderer.iconValue(dc, cx - DIV_GAP - aw / 2, _actionY, aw, :play, Theme.ACCENT, _resumeText, aStyle);
        Renderer.iconValue(dc, cx + DIV_GAP + aw / 2, _actionY, aw, :stop, Theme.BAD, _stopText, aStyle);
        // Bottom half: End half, then the dimmed Match Clock.
        var label = Renderer.endHalfLabel(c.getPeriod(), _settings.numPeriods(), false);
        Renderer.iconValue(dc, cx, _endHalfY, _endHalfW, :whistle, Theme.STOPPAGE, label,
            [END_ICON, END_LADDER, Theme.TEXT, null]);
        var clock = Format.mmss(Format.displayClockMs(c.clockMs(), halfMs, _settings.clockDown()));
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, _clockY, _clockFont, clock, centre);
        // Dividers: vertical at w/2 in the top half, horizontal at h/2.
        dc.setColor(Theme.DIM, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx, _divTop, cx, mid);
        var lw = Renderer.chord(dc, mid, mid);
        dc.drawLine(cx - lw / 2, mid, cx + lw / 2, mid);
        dc.setPenWidth(1);
        Renderer.drawIndicators(dc, INDICATOR_CY, c.isLocked(), false);
        // End-of-half alert while paused: banner once (Toast.mc header).
        Toast.halfTimeIfDue(c, c.periodLengthMin());
    }
    // Period label (MUTED) and, when > 0, "+mm:ss" stoppage (STOPPAGE), centred
    // together on the Period row.
    private function _drawPeriod(dc as Graphics.Dc, cx as Number, c as MatchController) as Void {
        var period = Periods.label(c.getPeriod(), _settings.numPeriods());
        var stoppage = c.stoppageMs();
        var vc = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        var pw = dc.getTextWidthInPixels(period, SMALL);
        var stop = stoppage > 0 ? "  " + Format.plusMmss(stoppage) : "";
        var sw = stop.length() > 0 ? dc.getTextWidthInPixels(stop, SMALL) : 0;
        // Count down before Period Length: "1H  ▼ left" (stoppage is 0 then).
        var down = Format.isCountingDown(c.clockMs(), c.periodLengthMs(), _settings.clockDown());
        var dw = down ? DOWN_GAP + Renderer.countDownHintWidth(dc, SMALL, _leftText) : 0;
        var x = cx - (pw + sw + dw) / 2;
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, _periodY, SMALL, period, vc);
        if (down) {
            Renderer.drawCountDownHint(dc, x + pw + DOWN_GAP + (dw - DOWN_GAP) / 2, _periodY, SMALL, Theme.MUTED, _leftText);
        }
        if (sw > 0) {
            dc.setColor(Theme.STOPPAGE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + pw, _periodY, SMALL, stop, vc);
        }
    }
}
