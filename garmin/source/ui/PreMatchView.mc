import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Sensor;
import Toybox.System;
import Toybox.WatchUi;

// Pre-match screen (design: "Views and delegates" PreMatchView row, Error
// Handling "Can't start"; Req 1.1, 1.2).
//
// Layout, top to bottom (phase 3 restyle): Theme.ball (26 px) over the app
// name; three 20 px icon rows (pin + "GPS --|weak|OK", pin in MUTED / STOPPAGE
// / ACCENT; heart + "HR --|OK", heart in MUTED / ACCENT; status text in TEXT,
// "--" rows in MUTED; whistle + "<Half Length> min × <Periods>" in TEXT);
// then a "Press to start" hint (XTINY, MUTED) only if it fits inside the
// circle. The whole block is centred vertically. Widths come from
// Renderer.chord. The name and status rows are ROW_H apart, less than
// FONT_SMALL's line height (its glyphs are much shorter).
// The Every-Second Data Recording tip is not shown here; it lives in Settings
// > "Recording tip" (TipView, bugfix 2.1).
//
// Status source: the controller's snapshot (gpsQuality, hrSensorOk) when it is
// populated. ActivityMetrics.read() returns an all-null snapshot when
// Activity.getActivityInfo() is null, which may happen before a Session
// exists, so a null field falls back to Position.getInfo().accuracy and
// Sensor.getInfo().heartRate read here (both API 1.0.0, cheap; read once per
// 1 Hz redraw). This keeps the PreMatch status working without a Session.
//
// Wiring (task 12.1):
//   var v = new PreMatchView(controller, settings);
//   return [v, new PreMatchDelegate(controller, method(:openSettings))];
class PreMatchView extends WatchUi.View {
    // GPS status levels (design: `--`/weak/OK from gpsQuality).
    const GPS_NONE = 0;   // null, QUALITY_NOT_AVAILABLE, QUALITY_LAST_KNOWN
    const GPS_WEAK = 1;   // QUALITY_POOR
    const GPS_OK = 2;     // QUALITY_USABLE, QUALITY_GOOD

    private var _controller as MatchController;
    private var _settings as SettingsModel;
    private var _title as String = "";
    private var _ok as String = "OK";
    private var _weak as String = "weak";
    private var _halfFmt as String = "$1$ × $2$";
    private var _hint as String = "";
    private var _ballCy as Number = 0;                 // header ball centre y
    private var _rows as Array<Row>? = null;           // title, GPS, HR, half
    private var _hintRow as Row? = null;               // "Press to start", null if it cannot fit

    // Maps a Position.QUALITY_* value (or null) to GPS_NONE / GPS_WEAK / GPS_OK.
    // "No fix" is accuracy < QUALITY_POOR (design Error Handling). Returns the
    // literal values because class constants are not reachable from a static.
    static function gpsStatus(q as Number?) as Number {
        if (q == null || q < Position.QUALITY_POOR) {
            return 0;  // GPS_NONE
        }
        if (q == Position.QUALITY_POOR) {
            return 1;  // GPS_WEAK
        }
        return 2;  // GPS_OK
    }

    function initialize(controller as MatchController, settings as SettingsModel) {
        View.initialize();
        _controller = controller;
        _settings = settings;
    }

    const BALL_SIZE = 26;
    const ICON_SIZE = 20;
    const ROW_H = 24;     // pitch of the name and status rows (FONT_SMALL)
    const TITLE_LADDER = [Graphics.FONT_SMALL] as Array<Graphics.FontDefinition>;
    function onLayout(dc as Graphics.Dc) as Void {
        _title = WatchUi.loadResource(Rez.Strings.AppName) as String;
        _ok = WatchUi.loadResource(Rez.Strings.StatusOk) as String;
        _weak = WatchUi.loadResource(Rez.Strings.StatusWeak) as String;
        _halfFmt = WatchUi.loadResource(Rez.Strings.HalfFormat) as String;
        _hint = WatchUi.loadResource(Rez.Strings.PressToStart) as String;
        var h = dc.getHeight();
        var hX = dc.getFontHeight(Graphics.FONT_XTINY);
        var bottom = h - 6;   // lowest usable y
        // Ball, name + 3 status rows, gap, hint (hX / 2 below the rows):
        // centred vertically, never above the old top margin.
        var total = BALL_SIZE + 2 + 4 * ROW_H + Layout.GAP + hX / 2 + hX;
        var y = (h - total) / 2;
        var minTop = (h * 6) / 240;
        if (y < minTop) {
            y = minTop;
        }
        _ballCy = y + BALL_SIZE / 2;
        y += BALL_SIZE + 2;
        var rows = [] as Array<Row>;
        for (var i = 0; i < 4; i++) {
            rows.add(new Row(y, ROW_H, Renderer.chord(dc, y, y + ROW_H)));
            y += ROW_H;
        }
        _rows = rows;
        y += Layout.GAP;
        // Hint: only where its full width fits inside the circle.
        _hintRow = _fitHint(dc, y + hX / 2, hX, bottom);
    }
    private function _fitHint(dc as Graphics.Dc, y as Number, hX as Number, bottom as Number) as Row? {
        var cw = Renderer.chord(dc, y, y + hX);
        if (y + hX > bottom || dc.getTextWidthInPixels(_hint, Graphics.FONT_XTINY) > cw) {
            return null;
        }
        return new Row(y, hX, cw);
    }
    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Theme.TEXT, Theme.BG);
        dc.clear();
        var rows = _rows;
        if (rows == null) {
            return;
        }
        var cx = dc.getWidth() / 2;
        Theme.ball(dc, cx, _ballCy, BALL_SIZE);
        Renderer.drawInRow(dc, rows[0], _title, TITLE_LADDER, Theme.TEXT);
        var snap = _controller.snapshot();
        var gps = gpsStatus(_gpsQuality(snap));
        var gpsText = "--";
        var gpsColor = Theme.MUTED;
        if (gps == GPS_OK) {
            gpsText = _ok;
            gpsColor = Theme.ACCENT;
        } else if (gps == GPS_WEAK) {
            gpsText = _weak;
            gpsColor = Theme.STOPPAGE;
        }
        // Only the icon carries the status colour; the text is TEXT, or MUTED for "--".
        _statusRow(dc, rows[1], :pin, gpsColor, "GPS " + gpsText, gps == GPS_NONE ? Theme.MUTED : Theme.TEXT);
        var hrOk = _hrOk(snap);
        var hrColor = hrOk ? Theme.ACCENT : Theme.MUTED;
        _statusRow(dc, rows[2], :heart, hrColor, "HR " + (hrOk ? _ok : "--"), hrOk ? Theme.TEXT : Theme.MUTED);
        var half = Lang.format(_halfFmt, [_settings.halfLength(), _settings.numPeriods()]);
        _statusRow(dc, rows[3], :whistle, Theme.TEXT, half, Theme.TEXT);
        var hint = _hintRow;
        if (hint != null) {
            Renderer.drawInRow(dc, hint, _hint, [Graphics.FONT_XTINY] as Array<Graphics.FontDefinition>,
                Theme.MUTED);
        }
    }
    // Icon + text centred in the row, within the row's chord width.
    private function _statusRow(dc as Graphics.Dc, row as Row, sym as Symbol, iconColor as Number,
            text as String, color as Number) as Void {
        Renderer.iconValue(dc, dc.getWidth() / 2, row.y + row.height / 2, row.maxWidth, sym, iconColor,
            text, [ICON_SIZE, Renderer.SMALL_LADDER, color, null]);
    }
    private function _gpsQuality(snap as MetricsSnapshot) as Number? {
        var q = snap.gpsQuality;
        if (q == null) {
            q = Position.getInfo().accuracy as Number?;
        }
        return q;
    }

    private function _hrOk(snap as MetricsSnapshot) as Boolean {
        var ok = snap.hrSensorOk;
        if (ok == null) {
            ok = Sensor.getInfo().heartRate != null;
        }
        return ok;
    }
}

// PreMatch input (design PreMatchView row): button -> start (toast "Can't
// start" if the Session could not be created), taps -> nothing (the base
// onDismissReminder returns false), hold -> the Settings callback, back ->
// not handled, so the system pops the root view and the app
// exits (no Session exists in PreMatch).
class PreMatchDelegate extends MatchInputDelegate {
    function initialize(controller as MatchController, onSettings as (Method() as Void)?) {
        MatchInputDelegate.initialize(controller, onSettings);
    }

    function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        var key = keyEvent.getKey();
        var handled = MatchInputDelegate.onKey(keyEvent);
        // Checked once, right after this press's onButton(): startFailed() is
        // set or cleared by every start attempt, so the toast shows once per
        // failed press and never on redraw.
        if ((key == WatchUi.KEY_ENTER || key == WatchUi.KEY_START)
                && _controller.getState() == MatchState.PRE_MATCH
                && _controller.startFailed()) {
            Toast.error(Rez.Strings.CantStart);
        }
        return handled;
    }

    // Back on the root view: let the system exit the app (design: "Back ->
    // exit app (no Session)"); no System.exit needed.
    function onBackDefault() as Boolean {
        return false;
    }
}
