import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Entry point: builds the adapters, SettingsModel, MatchController and
// ViewRouter, and drives the controller with a 1 Hz timer (Req 1.1, 1.2, 3.5,
// 6.5, 6.6, 10.6, 10.8).
//
// onStop stops the timer first, then calls onAppExit(), so no tick runs while
// the Session is being saved.
//
// APIs at minApiLevel 3.2.0: AppBase, Timer.Timer 1.0.0.
class FutbolApp extends Application.AppBase {
    private var _controller as MatchController?;
    private var _router as ViewRouter?;
    private var _timer as Timer.Timer?;
    // Debug builds only: usedMemory peak, logged once a minute (Req 10.5).
    (:debug) private var _memPeak as Number = 0;
    (:debug) private var _memTicks as Number = 0;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        var ports = _ports();
        var time = ports[0];
        var store = ports[1];
        var rec = ports[2];
        var met = ports[3];
        var gps = new GpsControl();
        var alr = new Alerts();
        var settings = new SettingsModel(store);
        settings.load();
        // Number of Periods is fixed at 2 in this version (no setting); correct
        // an older stored value once. Core keeps 1..4 for future extra time.
        if (settings.numPeriods() != 2) {
            settings.setNumPeriods(2, 1);
        }
        var c = new MatchController(rec, met, gps, alr, time, settings);
        var router = new ViewRouter(c, settings, new MenuOpener(c, settings), gps);
        c.setOnUpdate(router.method(:onUpdate));
        c.setOnStateChange(router.method(:onStateChange));
        _controller = c;
        _router = router;
        gps.enable();   // pre-match GPS status
        var t = new Timer.Timer();
        t.start(method(:onTick), 1000, true);
        _timer = t;
        _tourStart(c, settings, time);
    }
    // Port adapters. The tour build (scripts/build.sh tour, annotation :tour)
    // swaps in fakes; every other build uses the device adapters.
    (:notour)
    private function _ports() as [TimeSource, KeyValueStore, RecorderPort, MetricsPort] {
        return [new SystemTime(), new StorageStore(), new SessionRecorder(), new ActivityMetrics()];
    }
    (:notour)
    private function _tourStart(c as MatchController, settings as SettingsModel, time as TimeSource) as Void {
    }
    (:tour)
    private function _ports() as [TimeSource, KeyValueStore, RecorderPort, MetricsPort] {
        var time = new TourTime();
        var rec = new TourRecorder(time);
        return [time, new TourStore(), rec, new TourMetrics(rec)];
    }
    (:tour)
    private function _tourStart(c as MatchController, settings as SettingsModel, time as TimeSource) as Void {
        // The tour's Timer holds a Method bound to it, which keeps it alive.
        new Tour(c, settings, time as TourTime).start();
    }

    function onTick() as Void {
        var c = _controller;
        if (c != null) {
            c.tick();
        }
        _memCheck();
    }
    // Samples usedMemory every tick and logs the peak every 60 ticks.
    (:debug)
    private function _memCheck() as Void {
        var used = System.getSystemStats().usedMemory;
        if (used > _memPeak) {
            _memPeak = used;
        }
        _memTicks += 1;
        if (_memTicks >= 60) {
            _memTicks = 0;
            Log.i("FutbolApp", "mem peak " + _memPeak + " used " + used);
        }
    }
    (:release)
    private function _memCheck() as Void {
    }

    function onStop(state as Dictionary?) as Void {
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
        var c = _controller;
        if (c != null) {
            c.onAppExit();
        }
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return (_router as ViewRouter).preMatchViews();
    }
}
