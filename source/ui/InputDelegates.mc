import Toybox.Attention;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;
// Shared input base for every top-level screen (design: "Input mapping on
// vivoactive3m", "Views and delegates", lock bullets; Req 7.1, 7.2, 7.4, 7.5,
// 7.6). It turns platform events into InputPolicy values and maps the result
// to MatchController calls. It holds no match rules of its own.
//
// Mapping:
//   onKey KEY_ENTER / KEY_START -> controller.onButton(), even when locked;
//                                  in Playing once endHalfDue(): the
//                                  "Half time?" prompt instead (Req 7.7)
//   onTap                       -> InputPolicy.onTap -> onResumeTapped /
//                                  onStopTapped / onGoal (+ GOAL flash when the
//                                  score went up) / PausedEndHalf.confirm /
//                                  onDismissReminder() / onKick (Shootout)
//   onSwipe up/down             -> InputPolicy.onSwipe -> setPage()
//   onSwipe right, onKey KEY_ESC-> back: InputPolicy.onBack, else onBackDefault()
//   onHold, onKey KEY_MENU      -> locked: setLocked(false) + short vibe;
//                                  unlocked: the menu callback (if any)
//   unmapped key, hold / KEY_MENU with no menu callback
//                               -> consumed in every Match state
//                                  (InputPolicy.consumesUnmapped); PreMatch
//                                  leaves them to the system
//   onPress / onRelease         -> not handled
//
// Per-view delegates (tasks 11.2-11.5) subclass this and override only what
// they need:
//   pageIndex() / pageCount() / setPage(i)  views with pages (default: 1 page)
//   onDismissReminder(x, y) as Boolean      PreMatch reminder tap (default: no-op)
//   onBackDefault() as Boolean              back when InputPolicy does not consume
//                                           it (PreMatch, Summary). Return true if
//                                           handled; false lets the system apply
//                                           its default (on the root view: exit).
// The menu to open on hold is a callback passed to initialize, so this file
// does not depend on the Match Menu or SettingsMenu (only on the button prompt,
// HalfPromptDelegate in MatchMenu.mc): the wiring (12.1) passes
// the Match Menu opener for DataPage/Paused/Halftime, the Settings opener for
// PreMatch, and null for Summary.
//
// Unverified until on-device testing (design "Assumptions" 1, 2): the va3m
// button is expected as KEY_ENTER (the simulator's only key is "enter");
// KEY_START is accepted too. onHold is expected for touch-and-hold on the
// screen; a long press of the button is the system controls menu and never
// reaches the app. KEY_MENU is handled in case the device maps hold to it.
// Fallback if hold is intercepted: double-tap within 400 ms (not built).
// Some devices turn an unhandled SWIPE_RIGHT into KEY_ESC; both paths run the
// same back logic, and a second run only happens when the first did nothing.
class MatchInputDelegate extends WatchUi.InputDelegate {
    protected var _controller as MatchController;
    private var _onMenu as (Method() as Void)?;
    function initialize(controller as MatchController, onMenu as (Method() as Void)?) {
        InputDelegate.initialize();
        _controller = controller;
        _onMenu = onMenu;
    }
    // ---- Hooks for subclasses -------------------------------------------------
    function pageIndex() as Number {
        return 0;
    }
    function pageCount() as Number {
        return 1;
    }
    function setPage(page as Number) as Void {
    }
    function onDismissReminder(x as Number, y as Number) as Boolean {
        return false;
    }
    function onBackDefault() as Boolean {
        return false;
    }
    // ---- Platform callbacks --------------------------------------------------
    function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        var key = keyEvent.getKey();
        if (key == WatchUi.KEY_ENTER || key == WatchUi.KEY_START) {
            // Not gated by the lock: pause/resume/next Period work while locked
            // (Req 2.9, 7.1, 7.4). Once the half is due the button asks
            // Pause / End Half instead of pausing, also when locked (Req 7.7).
            if (_controller.endHalfDue()) {
                HalfPromptDelegate.open(_controller);
            } else {
                _controller.onButton();
            }
            return true;
        }
        if (key == WatchUi.KEY_ESC) {
            return _back();
        }
        if (key == WatchUi.KEY_MENU) {
            return _menuOrUnlock();
        }
        // Unknown key codes never reach the system default during a Match.
        return InputPolicy.consumesUnmapped(_controller.getState());
    }
    function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        var xy = clickEvent.getCoordinates();
        var x = xy[0];
        var y = xy[1];
        var ds = System.getDeviceSettings();
        var action = InputPolicy.onTap(_controller.getState(), _controller.isLocked(),
            pageIndex(), x, y, ds.screenWidth, ds.screenHeight, _controller.scoreEnabled());
        switch (action) {
            case InputPolicy.RESUME:
                _controller.onResumeTapped();
                break;
            case InputPolicy.STOP:
                _controller.onStopTapped();
                break;
            case InputPolicy.GOAL_HOME:
                _goal(true);
                break;
            case InputPolicy.GOAL_AWAY:
                _goal(false);
                break;
            case InputPolicy.END_HALF:
                PausedEndHalf.confirm(_controller);
                break;
            case InputPolicy.DISMISS_REMINDER:
                return onDismissReminder(x, y);
            case InputPolicy.KICK_HOME_SCORED:
            case InputPolicy.KICK_HOME_MISSED:
            case InputPolicy.KICK_AWAY_SCORED:
            case InputPolicy.KICK_AWAY_MISSED:
                // Shootout quadrants (Req 5.2); the controller ignores it while locked.
                _controller.onKick(action == InputPolicy.KICK_HOME_SCORED || action == InputPolicy.KICK_HOME_MISSED,
                    action == InputPolicy.KICK_HOME_SCORED || action == InputPolicy.KICK_AWAY_SCORED);
                break;
        }
        // Taps are swallowed on in-match screens, including NONE (Req 7.4).
        return true;
    }
    function onSwipe(swipeEvent as WatchUi.SwipeEvent) as Boolean {
        var dir = swipeEvent.getDirection();
        if (dir == WatchUi.SWIPE_RIGHT) {
            return _back();
        }
        var policyDir;
        if (dir == WatchUi.SWIPE_UP) {
            policyDir = InputPolicy.SWIPE_UP;
        } else if (dir == WatchUi.SWIPE_DOWN) {
            policyDir = InputPolicy.SWIPE_DOWN;
        } else {
            policyDir = InputPolicy.SWIPE_LEFT;
        }
        var page = pageIndex();
        var next = InputPolicy.onSwipe(_controller.isLocked(), policyDir, page, pageCount());
        if (next != page) {
            setPage(next);
            WatchUi.requestUpdate();
        }
        return true;
    }
    function onHold(clickEvent as WatchUi.ClickEvent) as Boolean {
        return _menuOrUnlock();
    }
    // ---- Internals -----------------------------------------------------------
    // Back (swipe right / KEY_ESC): consumed with no action during a Match or
    // while locked (Req 7.4, 7.6); otherwise the screen's own back applies.
    private function _back() as Boolean {
        if (InputPolicy.onBack(_controller.isLocked(), _controller.getState())) {
            return true;
        }
        return onBackDefault();
    }
    // Goal tap: onGoal, then the GOAL flash (Toast.goal) only when the score
    // actually went up (the controller may ignore the tap). Undo Goal lives in
    // the Match Menu and never flashes.
    private function _goal(home as Boolean) as Void {
        var before = home ? _controller.homeScore() : _controller.awayScore();
        _controller.onGoal(home);
        var h = _controller.homeScore();
        var a = _controller.awayScore();
        var after = home ? h : a;
        if (h != null && a != null && after != null && (before == null || after > before)) {
            Toast.goal(home, h, a);
        }
    }
    // Hold while locked is the deliberate unlock (Req 7.5); a tap is never a
    // hold, so accidental contact cannot unlock. Unlocked, it opens the menu
    // (Req 7.2).
    private function _menuOrUnlock() as Boolean {
        if (_controller.isLocked()) {
            _controller.setLocked(false);
            _shortVibe();
            WatchUi.requestUpdate();
            return true;
        }
        var cb = _onMenu;
        if (cb != null) {
            cb.invoke();
            return true;
        }
        // No menu (FULL TIME Break, Summary): consumed during a Match so the
        // system "options" gesture does not apply.
        return InputPolicy.consumesUnmapped(_controller.getState());
    }
    // 100 ms unlock confirmation; silent when vibration is off on the watch.
    // Attention.vibrate / VibeProfile are API 1.0.0, guarded like Alerts.mc.
    private function _shortVibe() as Void {
        if ((Attention has :vibrate) && System.getDeviceSettings().vibrateOn) {
            Attention.vibrate([new Attention.VibeProfile(100, 100)]);
        }
    }
}

// FULL TIME Break screen (extra-time-and-penalties Req 1.7, 11.7): the button
// reopens the Full-Time Decision; back is consumed by InputPolicy.onBack and
// taps are NONE in the base. No hold menu (onMenu null, as SummaryDelegate).
class FullTimeInputDelegate extends MatchInputDelegate {
    function initialize(controller as MatchController) {
        MatchInputDelegate.initialize(controller, null);
    }
    function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        var key = keyEvent.getKey();
        if (key == WatchUi.KEY_ENTER || key == WatchUi.KEY_START) {
            FullTimeDecisionDelegate.open(_controller);
            return true;
        }
        return MatchInputDelegate.onKey(keyEvent);
    }
}

// Shootout Screen (extra-time-and-penalties Req 5.2, 5.10, 6.4, 6.9): taps
// map to onKick in the base switch, hold / unlock / back / swipes are the
// base's. The button asks "End shootout?", also while locked.
class ShootoutDelegate extends MatchInputDelegate {
    function initialize(controller as MatchController, onMenu as Method() as Void) {
        MatchInputDelegate.initialize(controller, onMenu);
    }
    function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        var key = keyEvent.getKey();
        if (key == WatchUi.KEY_ENTER || key == WatchUi.KEY_START) {
            EndShootoutConfirmDelegate.confirm(_controller);
            return true;
        }
        return MatchInputDelegate.onKey(keyEvent);
    }
}

// "End shootout?" (Req 6.5, 6.6). YES is deferred by END_HALF_DELAY_MS like
// PausedEndHalf (the system pops the Confirmation after onResponse), then
// onEndShootoutConfirmed() runs only if the Match is still in SHOOTOUT. NO
// does nothing. _pending keeps the delegate and its Timer referenced.
class EndShootoutConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private static var _pending as EndShootoutConfirmDelegate?;
    private var _controller as MatchController;
    private var _timer as Timer.Timer?;

    // True while a confirmed YES waits for its timer; Toast.decidedIfDue
    // shows no banner then (the router switch to Summary is about to run).
    static function isPending() as Boolean {
        return _pending != null;
    }

    static function confirm(controller as MatchController) as Void {
        if (controller.getState() != MatchState.SHOOTOUT || _pending != null) {
            return;
        }
        WatchUi.pushView(
            new WatchUi.Confirmation(WatchUi.loadResource(Rez.Strings.EndShootoutConfirm) as String),
            new EndShootoutConfirmDelegate(controller), WatchUi.SLIDE_IMMEDIATE);
    }

    function initialize(controller as MatchController) {
        ConfirmationDelegate.initialize();
        _controller = controller;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            var t = new Timer.Timer();
            _timer = t;
            _pending = self;
            t.start(method(:onTimer), MatchMenuDelegate.END_HALF_DELAY_MS, false);
        }
        return true;
    }

    function onTimer() as Void {
        if (_timer == null) {
            return;
        }
        _timer = null;
        _pending = null;
        if (_controller.getState() == MatchState.SHOOTOUT) {
            _controller.onEndShootoutConfirmed();
        }
    }
}

// End half from the Paused screen's bottom half (bugfix spec 2.7). Pushes the
// same Confirmation as the Match Menu ("End 1st half?"). CONFIRM_NO does
// nothing: the system pops the dialog and Paused is shown unchanged.
// CONFIRM_YES is deferred by MatchMenuDelegate.END_HALF_DELAY_MS for the same
// reason as the Match Menu ("Why End Half is deferred" in MatchMenu.mc): the
// system pops the Confirmation after onResponse returns, so the router's view
// switch must run after that, with [Paused] on top (contract rule 3). When the
// timer fires, onEndHalfConfirmed() runs only if the Match is still Paused in
// the same Period, so a resume via the button in between cancels it.
// _pending keeps the delegate and its Timer referenced until the timer fires.
class PausedEndHalf extends WatchUi.ConfirmationDelegate {
    private static var _pending as PausedEndHalf?;

    private var _controller as MatchController;
    private var _period as Number;
    private var _timer as Timer.Timer?;

    // True while a confirmed YES waits for its timer; Toast.halfTimeIfDue
    // shows no banner then (the router switch to Halftime is about to run).
    static function isPending() as Boolean {
        return _pending != null;
    }

    static function confirm(controller as MatchController) as Void {
        if (controller.getState() != MatchState.PAUSED || _pending != null) {
            return;
        }
        var period = controller.getPeriod();
        WatchUi.pushView(
            new WatchUi.Confirmation(Renderer.endHalfLabel(period, controller.numPeriods(), true)),
            new PausedEndHalf(controller, period),
            WatchUi.SLIDE_IMMEDIATE
        );
    }

    function initialize(controller as MatchController, period as Number) {
        ConfirmationDelegate.initialize();
        _controller = controller;
        _period = period;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            var t = new Timer.Timer();
            _timer = t;
            _pending = self;
            t.start(method(:onTimer), MatchMenuDelegate.END_HALF_DELAY_MS, false);
        }
        return true;
    }

    function onTimer() as Void {
        if (_timer == null) {
            return;
        }
        _timer = null;
        _pending = null;
        var c = _controller;
        if (c.getState() == MatchState.PAUSED && c.getPeriod() == _period) {
            c.onEndHalfConfirmed();
        }
    }
}
