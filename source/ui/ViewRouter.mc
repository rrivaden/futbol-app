import Toybox.Lang;
import Toybox.WatchUi;

// Maps MatchState to the top-level view (design: "Views and delegates";
// Req 1.1, 1.2, 3.5, 6.5, 6.6, 10.6). Registered by FutbolApp as the
// controller's state-change and update callbacks.
//
// View-stack contract (SaveMenu.mc and MatchMenu.mc headers):
//   1. Entering SAVE_MENU: SaveMenuDelegate.open() pushes the menu over
//      Summary. No switch.
//   2. Leaving SAVE_MENU: popView() once (the menu), then switchToView() the
//      new top-level view. Nothing else is pushed; SaveMenu pushes its toast.
//   3. Any other change: switchToView() only. Overlays are already gone.
// The state-change callback has no arguments, so the router keeps the
// previous state itself to detect leaving SAVE_MENU.
//
// GPS: the controller turns GPS off when it returns to PreMatch after
// Save/Discard; the router turns it back on for the pre-match GPS status.
//
// One DataPageView is kept from the first Playing until the next PreMatch, so
// the page index survives Paused <-> Playing and Halftime.
//
// APIs at minApiLevel 3.2.0: switchToView, popView, requestUpdate 1.0.0.
class ViewRouter {
    private var _c as MatchController;
    private var _settings as SettingsModel;
    private var _opener as MenuOpener;
    private var _gps as GpsPort;
    private var _prev as MatchState.Id;
    private var _dataPage as DataPageView? = null;

    function initialize(controller as MatchController, settings as SettingsModel,
            opener as MenuOpener, gps as GpsPort) {
        _c = controller;
        _settings = settings;
        _opener = opener;
        _gps = gps;
        _prev = controller.getState();
    }

    // PreMatch view and delegate for getInitialView (Req 1.1).
    function preMatchViews() as [WatchUi.Views, WatchUi.InputDelegates] {
        var v = new PreMatchView(_c, _settings);
        return [v, new PreMatchDelegate(_c, _opener.method(:openSettings))];
    }

    // Controller update callback.
    function onUpdate() as Void {
        WatchUi.requestUpdate();
    }

    // Controller state-change callback.
    function onStateChange() as Void {
        var st = _c.getState();
        var prev = _prev;
        _prev = st;
        if (st == MatchState.SAVE_MENU) {
            if (prev != MatchState.SAVE_MENU) {
                SaveMenuDelegate.open(_c);   // rule 1
            }
            return;
        }
        if (prev == MatchState.SAVE_MENU) {
            WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);   // rule 2
        }
        var pair = _viewsFor(st);
        WatchUi.switchToView(pair[0], pair[1], WatchUi.SLIDE_IMMEDIATE);
        if (st == MatchState.FULL_TIME) {
            FullTimeDecisionDelegate.open(_c);   // over the Break screen, no extra tap
        }
    }

    private function _viewsFor(st as MatchState.Id) as [WatchUi.Views, WatchUi.InputDelegates] {
        switch (st) {
            case MatchState.PLAYING: {
                var dp = _dataPage;
                if (dp == null) {
                    dp = new DataPageView(_c, _settings);
                    _dataPage = dp;
                }
                return [dp, new DataPageDelegate(_c, dp, _opener.method(:openMatchMenu))];
            }
            case MatchState.PAUSED:
                return [new PausedView(_c, _settings), new MatchInputDelegate(_c, _opener.method(:openMatchMenu))];
            case MatchState.HALFTIME:
                return [new HalftimeView(_c, _settings), new MatchInputDelegate(_c, _opener.method(:openMatchMenu))];
            case MatchState.FULL_TIME:
                return [new HalftimeView(_c, _settings), new FullTimeInputDelegate(_c)];
            case MatchState.SHOOTOUT:
                return [new ShootoutView(_c, _settings), new ShootoutDelegate(_c, _opener.method(:openMatchMenu))];
            case MatchState.SUMMARY: {
                var sv = new SummaryView(_c, _settings);
                return [sv, new SummaryDelegate(_c, sv)];
            }
        }
        // PRE_MATCH
        _dataPage = null;
        _gps.enable();
        return preMatchViews();
    }
}
