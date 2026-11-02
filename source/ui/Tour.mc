import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;
// Screenshot tour (tour build only: `scripts/build.sh tour` -> bin/futbol-tour.prg).
// Everything in this file is (:tour); monkey.jungle excludes the `tour`
// annotation from the base build, so none of it reaches bin/futbol.prg or the
// test build. FutbolApp's (:tour) hooks swap in the ports below and start the
// script; the (:notour) hooks use the real adapters and do nothing.
//
// The script drives the REAL controller, router, views and openers with no
// input. Each step prints "TOUR <n> <name>" (tools/sim-docker/tour.sh captures
// the screen when it sees the line) and returns the delay before the next step.
// Time is faked by TourTime (System.getTimer() + an offset the script raises),
// so the Match Clock shows real minutes without waiting.

// System.getTimer() plus a forward jump the script controls.
(:tour)
class TourTime extends TimeSource {
    var offsetMs as Number = 0;
    function initialize() {
        TimeSource.initialize();
    }
    function nowMs() as Number {
        return System.getTimer() + offsetMs;
    }
}

// No-op recorder: create() succeeds, nothing touches ActivityRecording or FIT,
// and the Session timer is accounted like test/Fakes.mc FakeRecorder (runs
// only between start() and stop()).
(:tour)
class TourRecorder extends RecorderPort {
    private var _time as TourTime;
    private var _started as Boolean = false;
    private var _recording as Boolean = false;
    private var _accumMs as Number = 0;
    private var _startedAtMs as Number = 0;
    private var _createdAtMs as Number? = null;
    function initialize(time as TourTime) {
        RecorderPort.initialize();
        _time = time;
    }
    function create(fields as FieldSpec) as Boolean {
        _recording = true;
        _started = false;
        _accumMs = 0;
        _createdAtMs = _time.nowMs();
        return true;
    }
    function start() as Void {
        if (_recording && !_started) {
            _started = true;
            _startedAtMs = _time.nowMs();
        }
    }
    function stop() as Void {
        if (_started) {
            _accumMs += _time.nowMs() - _startedAtMs;
            _started = false;
        }
    }
    function save() as Boolean {
        stop();
        _recording = false;
        _createdAtMs = null;
        return true;
    }
    function discard() as Boolean {
        return save();
    }
    function isRecording() as Boolean {
        return _recording;
    }
    function timerMs() as Number {
        return _started ? _accumMs + _time.nowMs() - _startedAtMs : _accumMs;
    }
    function elapsedMs() as Number? {
        var c = _createdAtMs;
        return c == null ? null : _time.nowMs() - c;
    }
}

// Plausible metrics: HR 120..175 (sweeps with time), speed 1.5..5.5 m/s,
// distance and calories from the Session timer, GPS GOOD, HR sensor OK.
(:tour)
class TourMetrics extends MetricsPort {
    private var _rec as TourRecorder;
    private var _maxHr as Number = 0;
    function initialize(rec as TourRecorder) {
        MetricsPort.initialize();
        _rec = rec;
    }
    function read() as MetricsSnapshot {
        var s = new MetricsSnapshot();
        var t = _rec.timerMs();
        var sec = t / 1000;
        var phase = (System.getTimer() / 1000) % 12;   // 0..11, changes every second
        s.timerTimeMs = t;
        s.elapsedTimeMs = _rec.elapsedMs();
        var hr = 120 + phase * 5;                       // 120..175
        if (hr > _maxHr) {
            _maxHr = hr;
        }
        s.hr = hr;
        s.maxHr = _maxHr;
        s.avgHr = 148;
        s.speedMps = 1.5f + (phase % 5) * 1.0f;         // 1.5..5.5
        s.maxSpeedMps = 7.2f;
        s.distanceM = sec * 2.1f;                       // ~2.1 m/s average
        s.calories = sec / 6;
        s.gpsQuality = Position.QUALITY_GOOD;
        s.hrSensorOk = true;
        return s;
    }
}

// In-memory settings store, so the tour never changes the user's stored
// settings (Application.Storage is not touched).
(:tour)
class TourStore extends KeyValueStore {
    private var _d as Dictionary<String, Application.PropertyValueType>;
    function initialize() {
        KeyValueStore.initialize();
        _d = {} as Dictionary<String, Application.PropertyValueType>;
    }
    function getValue(k as String) as Application.PropertyValueType? {
        return _d[k];
    }
    function setValue(k as String, v as Application.PropertyValueType) as Boolean {
        _d[k] = v;
        return true;
    }
}

// The script. One one-shot Timer; each step returns its own delay.
(:tour)
class Tour {
    const STEP_MS = 3000;
    private var _c as MatchController;
    private var _settings as SettingsModel;
    private var _time as TourTime;
    private var _timer as Timer.Timer;
    private var _n as Number = 0;
    private var _settingsDelegate as SettingsMenuDelegate? = null;

    function initialize(c as MatchController, settings as SettingsModel, time as TourTime) {
        _c = c;
        _settings = settings;
        _time = time;
        _timer = new Timer.Timer();
        // Score pills and the Undo Goal row need score tracking on at kickoff.
        settings.setScoreEnabled(true);
    }

    function start() as Void {
        // First step after the PreMatch view has drawn.
        _timer.start(method(:onStep), 2000, false);
    }

    function onStep() as Void {
        var next = _step(_n);
        _n += 1;
        if (next > 0) {
            _timer.start(method(:onStep), next, false);
        }
    }

    private function _mark(name as String) as Void {
        System.println("TOUR " + _n + " " + name);
    }

    // Advance the fake clock so the Match Clock reads `ms` (approximately).
    private function _clockTo(ms as Number) as Void {
        var delta = ms - _c.clockMs();
        if (delta > 0) {
            _time.offsetMs += delta;
        }
        _c.tick();
    }

    private function _pop() as Void {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
    }

    // The router keeps its DataPageView private and creates SummaryView
    // inline, and WatchUi.getCurrentView needs API 3.3.0 (vivoactive3m is
    // 3.2.0), so page changes switch to a fresh instance of the real view
    // with its real delegate at the wanted page.
    private function _dataPage(p as Number) as Void {
        var v = new DataPageView(_c, _settings);
        v.setPage(p);
        var opener = new MenuOpener(_c, _settings);
        WatchUi.switchToView(v, new DataPageDelegate(_c, v, opener.method(:openMatchMenu)),
            WatchUi.SLIDE_IMMEDIATE);
    }

    private function _summaryPage(p as Number) as Void {
        var v = new SummaryView(_c, _settings);
        v.setPage(p);
        WatchUi.switchToView(v, new SummaryDelegate(_c, v), WatchUi.SLIDE_IMMEDIATE);
    }

    private function _goal(home as Boolean) as Void {
        // Same as MatchInputDelegate._goal: onGoal, then the GOAL flash.
        _c.onGoal(home);
        var h = _c.homeScore();
        var a = _c.awayScore();
        if (h != null && a != null) {
            Toast.goal(home, h, a);
        }
    }

    // Returns the delay in ms before the next step; 0 ends the tour.
    private function _step(n as Number) as Number {
        var halfMs = _settings.halfLength() * 60000;
        switch (n) {
            case 0:
                _mark("prematch");
                return STEP_MS;
            case 1:
                _c.onButton();                       // kickoff -> Playing
                _mark("kickoff");
                return STEP_MS;
            case 2:
                _clockTo(7 * 60000);
                _goal(true);
                _mark("goal-home");                  // GOAL flash, 1 s
                return STEP_MS;
            case 3:
                _clockTo(12 * 60000);
                _goal(false);
                _mark("goal-away");
                return STEP_MS;
            case 4:
                _clockTo(18 * 60000);
                _goal(true);                         // 2-1, flash expires before step 5
                return 1500;
            case 5:
                _clockTo(20 * 60000);
                _c.onButton();                       // Playing -> Paused, before Half Length
                _mark("paused-countdown");           // Count down on by default: "▼ left"
                return STEP_MS;
            case 6:
                PausedEndHalf.confirm(_c);           // bottom-half tap
                _mark("paused-end-half-confirm");    // "End 1st half?"
                return STEP_MS;
            case 7:
                _pop();                              // decline: Paused unchanged
                _c.onButton();                       // Paused -> Playing
                _clockTo(halfMs / 2 + 23000);
                _dataPage(0);
                _mark("data-page0");
                return STEP_MS;
            case 8:
                _dataPage(1);
                _mark("data-page1");
                return STEP_MS;
            case 9:
                _dataPage(0);
                _clockTo(halfMs + 95000);            // alert fires on this tick
                _mark("halftime-banner");            // banner pushed by DataPageView, 3 s
                return 4000;
            case 10:
                _c.tick();
                _mark("stoppage");                   // banner gone, +1:35 stoppage
                return STEP_MS;
            case 11:
                HalfPromptDelegate.open(_c);
                _mark("half-prompt");
                return STEP_MS;
            case 12:
                _pop();                              // prompt
                _c.onButton();                       // Playing -> Paused
                _mark("paused");                     // Stoppage in the Period row
                return STEP_MS;
            case 13:
                MatchMenuDelegate.open(_c, _settings);
                _mark("match-menu");
                return STEP_MS;
            case 14:
                WatchUi.pushView(new WatchUi.Confirmation(
                    Renderer.endHalfLabel(_c.getPeriod(), _settings.numPeriods(), true)),
                    new WatchUi.ConfirmationDelegate(), WatchUi.SLIDE_IMMEDIATE);
                _mark("end-half-confirm");
                return STEP_MS;
            case 15:
                _pop();                              // confirmation
                _pop();                              // match menu
                _c.onEndHalfConfirmed();             // -> Halftime
                _time.offsetMs += 4 * 60000 + 12000; // 4:12 into the break
                _c.tick();
                _mark("halftime");
                return STEP_MS;
            case 16:
                MatchMenuDelegate.open(_c, _settings);
                _mark("halftime-menu");
                return STEP_MS;
            case 17:
                _pop();
                _c.onButton();                       // Halftime -> Playing, period 2
                _clockTo(9 * 60000);
                _mark("second-half");                // counts down by default, "left" hint
                return STEP_MS;
            case 18:
                _clockTo(halfMs + 40000);            // last-period alert fires
                _mark("fulltime-banner");            // "FULL TIME"
                return 4000;                         // let the banner expire
            case 19:
                HalfPromptDelegate.open(_c);
                _mark("full-time-prompt");           // "Full time?"
                return STEP_MS;
            case 20:
                _pop();                              // prompt
                MatchMenuDelegate.open(_c, _settings);
                _mark("match-menu-2nd");             // "End 2nd half"
                return STEP_MS;
            case 21: {
                _pop();                              // match menu
                _c.applyKnockout(true);              // read at End 2nd half
                var d = SettingsMenuDelegate.create(_c, _settings);
                d.focus(:knockout);
                d.push();
                _mark("settings-knockout");
                return STEP_MS;
            }
            case 22:
                _pop();                              // settings
                _c.onEndHalfConfirmed();             // Knockout on -> FULL_TIME, router pushes the decision
                _mark("fulltime-decision");          // "Extra time?"
                return STEP_MS;
            case 23:
                _pop();                              // decision (Back): FULL TIME Break screen
                _time.offsetMs += 45000;
                _c.tick();
                _mark("fulltime-break");
                return STEP_MS;
            case 24:
                _c.onExtraTimeChosen();              // as FullTimeDecisionDelegate :et -> ET Break
                _time.offsetMs += 2 * 60000 + 10000;
                _c.tick();
                _mark("et-break");
                return STEP_MS;
            case 25:
                _c.onButton();                       // ET Break -> Playing, ET1
                _clockTo(6 * 60000 + 20000);
                _mark("et1-data-page");              // counts down from the ET Length
                return STEP_MS;
            case 26:
                _clockTo(_settings.etLength() * 60000 + 30000);   // end-of-half alert
                _mark("et1-banner");
                return 4000;                         // let the banner expire
            case 27:
                HalfPromptDelegate.open(_c);
                _mark("et1-prompt");
                return STEP_MS;
            case 28:
                _pop();                              // prompt
                _c.onEndHalfConfirmed();             // ET1 -> ET Halftime
                _time.offsetMs += 60000;
                _c.tick();
                _mark("et-halftime");
                return STEP_MS;
            case 29:
                _c.onButton();                       // ET Halftime -> Playing, ET2
                _clockTo(_settings.etLength() * 60000 + 20000);   // last ET alert
                _mark("et2-banner");
                return 4000;
            case 30:
                _c.onEndHalfConfirmed();             // ET2 -> FULL_TIME, router pushes the decision
                _mark("penalties-decision");         // "Penalties?"
                return STEP_MS;
            case 31:
                _pop();                              // as FullTimeDecisionDelegate :pens
                _c.onPenaltiesChosen();              // -> SHOOTOUT
                _c.onKick(true, true);               // H1 scored
                _c.onKick(false, true);              // A1 scored
                _c.onKick(true, true);               // H2 scored
                _c.onKick(false, false);             // A2 missed
                _c.onKick(true, true);               // H3 scored
                _c.onKick(false, true);              // A3 scored: 3-2, undecided
                _mark("shootout");
                return STEP_MS;
            case 32:
                _c.onKick(true, false);              // H4 missed: 3-2 (4 + 3 Kicks)
                _c.onKick(false, false);             // A4 missed: 3-2 (4 + 4), away can still reach 3
                _c.onKick(true, true);               // H5 scored: 4-2 (5 + 4), away max 3 -> decided
                _mark("shootout-decided");           // decided banner
                return 4000;                         // let the banner expire
            case 33:
                _mark("shootout-decided-hint");      // decided Shootout screen without the banner, 5 + 4 Kick marks
                return STEP_MS;
            case 34:
                EndShootoutConfirmDelegate.confirm(_c);
                _mark("end-shootout-confirm");
                return STEP_MS;
            case 35:
                _pop();                              // decline
                MatchMenuDelegate.open(_c, _settings);
                _mark("shootout-menu");
                return STEP_MS;
            case 36:
                _pop();                              // match menu
                _c.onEndShootoutConfirmed();         // -> Summary(ENDED_AT_SHOOTOUT)
                _mark("summary-pens");               // ET halves, "(4-2 pen)"
                return STEP_MS;
            case 37:
                _time.offsetMs += 60000;             // Session elapsed keeps growing
                _c.tick();
                _summaryPage(0);
                _mark("summary-later");              // Elapsed must match summary-pens
                return STEP_MS;
            case 38:
                _summaryPage(1);
                _mark("summary-page1");
                return STEP_MS;
            case 39:
                _summaryPage(2);
                _mark("summary-page2");
                return STEP_MS;
            case 40:
                _summaryPage(3);
                _mark("summary-page3");              // "1st ET half"
                return STEP_MS;
            case 41:
                _summaryPage(4);
                _mark("summary-page4");              // "2nd ET half"
                return STEP_MS;
            case 42:
                _c.onSummaryDone();                  // -> SAVE_MENU, router pushes it
                _mark("save-menu");
                return STEP_MS;
            case 43:
                if (_c.onSaveChosen()) {             // router pops, -> PreMatch
                    Toast.ok(Rez.Strings.Saved);
                }
                _mark("toast-ok");
                return STEP_MS;
            case 44:
                _settingsDelegate = SettingsMenuDelegate.open(_c, _settings);
                _mark("settings");
                return STEP_MS;
            case 45: {
                var d = _settingsDelegate;
                if (d != null) {
                    d.onSelect(new WatchUi.MenuItem("", null, :recTip, null));
                }
                _mark("settings-recording-tip");     // pushes TipView
                return STEP_MS;
            }
            case 46: {
                _pop();                              // tip
                _pop();                              // settings, reopened focused
                var d = SettingsMenuDelegate.create(_c, _settings);
                d.focus(:clockDown);
                d.push();
                _settingsDelegate = d;
                _mark("settings-count-down");
                return STEP_MS;
            }
            case 47: {
                var d = _settingsDelegate;
                if (d != null) {
                    d.onSelect(new WatchUi.MenuItem("", null, :halfLen, null));
                }
                _mark("settings-half-length");
                return STEP_MS;
            }
            case 48: {
                _pop();                              // half-length sub-menu
                var d = _settingsDelegate;
                if (d != null) {
                    d.onSelect(new WatchUi.MenuItem("", null, :etLen, null));
                }
                _mark("settings-et-length");
                return STEP_MS;
            }
            case 49:
                _pop();                              // ET-length sub-menu
                _pop();                              // settings
                Toast.error(Rez.Strings.SaveFailed);
                _mark("toast-error");
                return STEP_MS;
            case 50:
                _mark("end");
                return 0;
        }
        return 0;
    }
}
