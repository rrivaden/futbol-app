import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Timer;
import Toybox.WatchUi;
// Short full-screen overlay that pops itself. Three uses:
//   Toast.show(msg)              plain message, 1.5 s (design: SaveMenu
//                                "Toast("Saved")", Error Handling toasts "Can't
//                                start", "Save failed", "Discard failed", "Not
//                                saved", "No goals"). msg is a Rez.Strings id or
//                                a String. Thin Theme.MUTED ring, no icon.
//   Toast.ok(msg)                same, check icon and Theme.ACCENT ring ("Saved").
//   Toast.error(msg)             same, cross icon and Theme.BAD ring (failures).
//   Toast.info(msg, sym)         same, Theme.icon sym (TEXT) and MUTED ring
//                                ("No goals" with :net).
//   Toast.goal(home, h, a)       GOAL flash, ~1 s: black background, 8 px
//                                ring in the scoring team's colour (Theme.HOME
//                                / Theme.AWAY), ball, "GOAL!" in TEXT, and the
//                                new score with the scorer's number in its
//                                team colour, the other in TEXT. Pushed by MatchInputDelegate after an
//                                accepted onGoal (score went up); never on undo.
//   Toast.halfTimeIfDue(c, min)  End-of-half banner, ~3 s: "HALF TIME",
//                                "FULL TIME" (last regulation half), "ET HALF
//                                TIME" or "END OF ET" (Renderer.endText);
//                                black background, Theme.STOPPAGE ring,
//                                whistle and title, and the Period Length in TEXT.
//                                Called from DataPageView / PausedView onUpdate.
//   Toast.decidedIfDue(c)        Shootout decided banner, ~3 s: "HOME WINS
//                                4-3" / "AWAY WINS 4-3", ACCENT ring, once per
//                                decidedCount() change. From ShootoutView.
// All share one class; the options Dictionary (:bg, :ring, :sub, :score,
// :goalHome, :ms)
// picks the background, an optional edge ring (also the title / icon colour),
// the second line and the duration; :icon is the plain toast's icon symbol.
//
// Overlay contract (ViewRouter header, rule 3 "overlays are already gone"):
//   - An overlay never changes MatchState and never calls the controller.
//     It only pops itself: on its timer, or on any input (ToastDelegate:
//     tap, key, swipe or hold dismisses it and does nothing else).
//   - Because input is the only thing that changes MatchState and the overlay
//     owns the input while it is on top, no state change (and so no router
//     switchToView) can happen underneath a visible overlay.
//   - The timer runs only while the overlay is visible: onShow starts it and
//     onHide stops it, so it can never pop a different view.
//   - Half-time banner, once per alert: MatchController.alertCount() goes up
//     by one per end-of-half alert and is never reset. The last value seen is
//     kept here (_seenAlerts). halfTimeIfDue pushes the banner only when the
//     count moved AND the Match Clock is still at or past Period Length; else it
//     just records the count. A view's onUpdate runs only while it is the top
//     view, so the banner is never pushed over a menu: an alert that fires
//     while a menu is open shows when the menu closes if the half is still
//     due, and is dropped if the menu ended the half (clock reset).
//   - No banner while a confirmed End half (PausedEndHalf.isPending) or End
//     shootout (EndShootoutConfirmDelegate.isPending) waits for its deferred
//     view switch; the count stays unseen until then.
// APIs: View, pushView, popView, loadResource, Timer.Timer start/stop 1.0.0.
class Toast extends WatchUi.View {
    const DURATION_MS = 1500;
    static const GOAL_MS = 1000;
    static const BANNER_MS = 3000;
    private const ICON_SIZE = 30;   // ball / whistle above the title, px
    private const RING_PEN = 4;     // HALF TIME edge ring, px
    private const GOAL_PEN = 8;     // GOAL flash edge ring, px
    private const THIN_PEN = 2;     // plain toast edge ring, px
    private static var _seenAlerts as Number = 0;
    private static var _seenDecided as Number = 0;
    private var _msg as String;
    private var _opts as Dictionary;
    private var _timer as Timer.Timer?;

    static function show(msg as String or ResourceId) as Void {
        _plain(msg, null, Theme.MUTED);
    }
    static function ok(msg as String or ResourceId) as Void {
        _plain(msg, :check, Theme.ACCENT);
    }
    static function error(msg as String or ResourceId) as Void {
        _plain(msg, :cross, Theme.BAD);
    }
    static function info(msg as String or ResourceId, sym as Symbol) as Void {
        _plain(msg, sym, Theme.MUTED);
    }
    private static function _plain(msg as String or ResourceId, sym as Symbol?, ring as Number) as Void {
        WatchUi.pushView(new Toast(msg, {:icon => sym, :ring => ring}), new WatchUi.InputDelegate(),
            WatchUi.SLIDE_IMMEDIATE);
    }

    // GOAL flash for the team that scored, with the new score.
    static function goal(home as Boolean, h as Number, a as Number) as Void {
        WatchUi.pushView(new Toast(WatchUi.loadResource(Rez.Strings.GoalFlash) as String,
            {:ring => home ? Theme.HOME : Theme.AWAY, :goalHome => home, :score => [h, a], :ms => GOAL_MS}),
            new ToastDelegate(), WatchUi.SLIDE_IMMEDIATE);
    }

    // End-of-half banner for the current Period (Renderer.endText of
    // Periods.endKind: HALF TIME, FULL TIME in the last regulation half,
    // ET HALF TIME, END OF ET), at most once per end-of-half alert (see
    // header). periodMin is the Period Length (c.periodLengthMin()).
    static function halfTimeIfDue(c as MatchController, periodMin as Number) as Void {
        var n = c.alertCount();
        if (n == _seenAlerts) {
            return;
        }
        // A confirmed End half is about to switch to Halftime: no banner over
        // Paused, and the alert stays unseen until the deferred action ran.
        if (PausedEndHalf.isPending()) {
            return;
        }
        _seenAlerts = n;
        if (c.clockMs() < periodMin * 60000) {
            return;
        }
        var text = Renderer.endText(Periods.endKind(c.getPeriod(), c.numPeriods()), false);
        WatchUi.pushView(new Toast(text,
            {:ring => Theme.STOPPAGE, :sub => Format.mmss(periodMin * 60000), :ms => BANNER_MS}),
            new ToastDelegate(), WatchUi.SLIDE_IMMEDIATE);
    }

    // Decided banner "HOME WINS 4-3" / "AWAY WINS 4-3" (winner's score
    // first), ACCENT ring, BANNER_MS, once per decidedCount() change (same
    // _seen pattern as halfTimeIfDue; Req 6.1, 6.3). Called from ShootoutView.
    static function decidedIfDue(c as MatchController) as Void {
        var n = c.decidedCount();
        if (n == _seenDecided) {
            return;
        }
        // A confirmed End shootout is about to switch to Summary: no banner.
        if (EndShootoutConfirmDelegate.isPending()) {
            return;
        }
        _seenDecided = n;
        var sh = c.shootout();
        if (sh == null || !sh.isDecided()) {
            return;
        }
        var home = sh.winner() == Shootout.HOME;
        var a = sh.score(home);
        var b = sh.score(!home);
        var text = Lang.format(WatchUi.loadResource(home ? Rez.Strings.HomeWinsFormat : Rez.Strings.AwayWinsFormat) as String,
            [a.toString() + "-" + b.toString()]);
        WatchUi.pushView(new Toast(text, {:ring => Theme.ACCENT, :ms => BANNER_MS}),
            new ToastDelegate(), WatchUi.SLIDE_IMMEDIATE);
    }

    function initialize(msg as String or ResourceId, opts as Dictionary) {
        View.initialize();
        _msg = (msg instanceof String) ? msg : (WatchUi.loadResource(msg) as String);
        _opts = opts;
    }

    function onShow() as Void {
        var ms = _opts[:ms] as Number?;
        var t = new Timer.Timer();
        t.start(method(:onTimeout), ms != null ? ms : DURATION_MS, false);
        _timer = t;
    }

    function onHide() as Void {
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
    }

    function onTimeout() as Void {
        // Already dismissed (onHide cleared the timer): a queued expiry must
        // not pop the view below, as PausedEndHalf.onTimer.
        if (_timer == null) {
            return;
        }
        _timer = null;
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var bgOpt = _opts[:bg] as Number?;
        var bg = bgOpt != null ? bgOpt : Theme.BG;
        var fg = Theme.onColor(bg);
        dc.setColor(fg, bg);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var sub = _opts[:sub] as String?;
        var score = _opts[:score] as Array<Number>?;
        var cx = w / 2;
        var ring = _opts[:ring] as Number?;
        if (sub == null && score == null) {
            // Plain toast: thin edge ring, optional icon above the centre and
            // one text row just below it; 80% of the width stays inside a
            // round screen at mid-height.
            if (ring != null) {
                dc.setColor(ring, Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth(THIN_PEN);
                dc.drawCircle(cx, h / 2, (w < h ? w : h) / 2 - THIN_PEN);
                dc.setPenWidth(1);
            }
            var fh = dc.getFontHeight(Graphics.FONT_MEDIUM);
            var sym = _opts[:icon] as Symbol?;
            var ty = (h - fh) / 2;
            if (sym != null) {
                ty = h / 2 + 2;
                Theme.icon(dc, sym, cx, h / 2 - ICON_SIZE / 2 - 4, ICON_SIZE,
                    (ring == null || ring == Theme.MUTED) ? fg : ring, bg);
            }
            Renderer.drawInRow(dc, new Row(ty, fh, (w * 8) / 10), _msg, Renderer.VALUE_LADDER, fg);
            return;
        }
        // Title above the centre, big value below it; icon above the title.
        // The GOAL flash keeps its title in TEXT; the ring carries the colour.
        var titleColor = fg;
        if (ring != null) {
            var pen = score != null ? GOAL_PEN : RING_PEN;
            titleColor = score != null ? fg : ring;
            dc.setColor(ring, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(pen);
            dc.drawCircle(cx, h / 2, (w < h ? w : h) / 2 - (score != null ? pen / 2 + 1 : pen));
            dc.setPenWidth(1);
        }
        var titleRow = new Row(h / 2 - dc.getFontHeight(Graphics.FONT_LARGE) - 4,
            dc.getFontHeight(Graphics.FONT_LARGE), (w * 3) / 4);
        if (score != null) {
            Theme.ball(dc, cx, titleRow.y - ICON_SIZE / 2 - 4, ICON_SIZE);
        } else {
            Theme.whistle(dc, cx, titleRow.y - ICON_SIZE / 2 - 4, ICON_SIZE, titleColor, bg);
        }
        Renderer.drawInRow(dc, titleRow, _msg,
            [Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL] as Array<Graphics.FontDefinition>,
            titleColor);
        var font = Graphics.FONT_NUMBER_HOT;
        var vy = h / 2 + 2;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        if (score != null) {
            // "H - A": number fonts hold digits only, so the dash is a bar.
            // Scorer's number in the ring (team) colour, the other in TEXT.
            var gap = 14;
            var homeGoal = _opts[:goalHome] == true;
            var team = ring != null ? ring : fg;
            dc.setColor(homeGoal ? team : fg, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx - gap, vy, font, score[0].toString(), Graphics.TEXT_JUSTIFY_RIGHT);
            dc.setColor(homeGoal ? fg : team, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx + gap, vy, font, score[1].toString(), Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            var fh = dc.getFontHeight(font);
            dc.fillRectangle(cx - 7, vy + fh / 2 - 3, 14, 6);
        } else if (sub != null) {
            if (dc.getTextWidthInPixels(sub, font) > (w * 3) / 4) {
                font = Graphics.FONT_NUMBER_MEDIUM;
            }
            dc.drawText(cx, vy, font, sub, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }
}

// Input for the GOAL flash and HALF TIME banner: any tap, key, swipe or hold
// dismisses the overlay early and does nothing else (no MatchState change),
// so the button is never swallowed for long at the end of a half.
class ToastDelegate extends WatchUi.InputDelegate {
    function initialize() {
        InputDelegate.initialize();
    }
    function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        return _dismiss();
    }
    function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        return _dismiss();
    }
    function onSwipe(swipeEvent as WatchUi.SwipeEvent) as Boolean {
        return _dismiss();
    }
    function onHold(clickEvent as WatchUi.ClickEvent) as Boolean {
        return _dismiss();
    }
    private function _dismiss() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
}
