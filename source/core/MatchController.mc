import Toybox.Lang;
import Toybox.System;

// Match controller (design: "MatchController (core)", state diagram and
// "Controller state"). The single owner of match state and the only caller of
// the ports. Pure core: no WatchUi, ActivityRecording, Position, Attention or
// Application.Storage. Screen updates and view switching reach the UI through
// the two callbacks set by FutbolApp / the ViewRouter.
//
// Every intent follows the same pattern:
//   1. MatchState.allows(state, intent) is checked first; a disallowed intent
//      is a no-op (logged at debug level).
//   2. Port side effects run in the order shown in the state diagram.
//   3. The state changes last, then the callbacks fire.
//
// Task 7.1: lifecycle intents (start, pause, resume, next Period, Stop, leave
// Summary). Task 7.2: End Half, Save/Discard/Resume, tick, lock, exit, settings
// wrappers and the read model. Task 7.3: goals, undo, position and the score
// read model.
class MatchController {
    // Ports and settings.
    private var _rec as RecorderPort;
    private var _met as MetricsPort;
    private var _gps as GpsPort;
    private var _alr as AlertPort;
    private var _time as TimeSource;
    private var _settings as SettingsModel;

    // Controller state (design: Data Models, "Controller state").
    private var _state as MatchState.Id = MatchState.PRE_MATCH;
    private var _period as Number = 0;                     // 0 in PreMatch
    private var _endReason as MatchState.EndReason? = null; // set on entering Summary
    private var _clock as MatchClock;
    private var _alertFired as Boolean = false;            // per Period (Req 4.2)
    private var _alertCount as Number = 0;                 // end-of-half alerts fired, never reset
    private var _halftimeStartMs as Number? = null;        // set while in Halftime
    // Halftime duration frozen at End Match (Summary/SaveMenu after
    // ENDED_AT_HALFTIME); a Resume continues the halftime timer from it.
    private var _halftimeHeldMs as Number = 0;
    // Session elapsed time frozen when Summary is entered via STOPPED, FINISHED
    // or ENDED_AT_HALFTIME (summaryElapsedMs). Cleared on Resume and on reset.
    private var _elapsedFrozen as Boolean = false;
    private var _frozenElapsedMs as Number? = null;
    private var _locked as Boolean = false;                // cleared on Summary and PreMatch
    private var _stats as PeriodStatsAccumulator;
    private var _score as ScoreTracker? = null;            // null if score off at match start
    // Which FIT fields exist in this Session (the design's `fieldsCreated`):
    // lap + session fields always, score fields iff fieldSpec.scoreFields.
    private var _fieldSpec as FieldSpec? = null;
    // Metrics read on the last tick (snapshot()).
    private var _snapshot as MetricsSnapshot;

    // Knockout state (extra-time-and-penalties design: Data Models).
    // _koFields: Knockout At Kickoff, so the Session has fields 7..9.
    // _etPlayed: Extra time was chosen (et_length written, Number of Periods
    //            frozen). _shootout: non-null once a Shootout was started.
    // _gpsOff:   GPS was turned off in the Match (End half) and not yet back
    //            on; lets Resume(FINISHED) re-enable GPS after FULL_TIME.
    //            Tracking only: it adds no GPS call.
    private var _koFields as Boolean = false;
    private var _etPlayed as Boolean = false;
    private var _shootout as Shootout? = null;
    private var _gpsOff as Boolean = false;
    // Undecided-to-decided Shootout changes since the app started. Never
    // reset (like _alertCount), so the UI shows the decided banner once per
    // change by remembering the last value it saw.
    private var _decidedCount as Number = 0;

    // "Can't start" reporting: true after a PreMatch button press whose
    // recorder.create() failed; cleared by the next start attempt. The UI reads
    // startFailed() after onButton() (or in the update callback) and shows the
    // "Can't start" toast (design: Error Handling).
    private var _startFailed as Boolean = false;

    // UI callbacks (no WatchUi import here).
    private var _onUpdate as (Method() as Void)? = null;
    private var _onStateChange as (Method() as Void)? = null;

    function initialize(rec as RecorderPort, met as MetricsPort, gps as GpsPort, alr as AlertPort,
                        time as TimeSource, settings as SettingsModel) {
        _rec = rec;
        _met = met;
        _gps = gps;
        _alr = alr;
        _time = time;
        _settings = settings;
        _clock = new MatchClock(time);
        _stats = new PeriodStatsAccumulator(_time);
        _snapshot = new MetricsSnapshot();
    }

    // Called after every accepted intent and every tick;
    // FutbolApp wires it to WatchUi.requestUpdate().
    function setOnUpdate(cb as (Method() as Void)?) as Void {
        _onUpdate = cb;
    }

    // Called after every state change; the ViewRouter reads getState() and
    // switches views.
    function setOnStateChange(cb as (Method() as Void)?) as Void {
        _onStateChange = cb;
    }

    // ---- Intents -----------------------------------------------------------

    // Physical Button (Req 7.1): dispatch by state.
    function onButton() as Void {
        if (!_allowed(MatchState.BUTTON)) {
            return;
        }
        switch (_state) {
            case MatchState.PRE_MATCH:
                _startMatch();
                break;
            case MatchState.PLAYING:
                _pause();
                break;
            case MatchState.PAUSED:
                _resume();
                break;
            case MatchState.HALFTIME:
                _nextPeriod();
                break;
            case MatchState.SUMMARY:
                _leaveSummary();
                break;
        }
    }

    // Paused Screen top half (Req 2.6). Taps are ignored while locked (Req 2.9).
    function onResumeTapped() as Void {
        if (_locked || !_allowed(MatchState.RESUME_TAP)) {
            return;
        }
        _resume();
    }

    // Paused Screen top-right quadrant (Req 2.7, 6.1): Summary with endReason
    // STOPPED. The Period is not ended, so the Match Clock keeps running (Req
    // 6.7); the Session timer, running since kickoff, stops at Summary entry.
    // Elapsed is frozen at the Stop for the Summary Screen (Req 2.8).
    function onStopTapped() as Void {
        if (_locked || !_allowed(MatchState.STOP_TAP)) {
            return;
        }
        _freezeElapsed(_met.read());
        _enterSummary(MatchState.STOPPED);
    }

    // Back on the Summary Screen (Req 6.4).
    function onSummaryDone() as Void {
        if (!_allowed(MatchState.SUMMARY_DONE)) {
            return;
        }
        _leaveSummary();
    }

    // End Half confirmed from the Match Menu (Req 4.4, 4.8, 5.1, 5.3, 9.3).
    // Periods end only here (Req 4.9).
    // The Session timer keeps running through every Break; it stops only at
    // Summary entry (in-match-focus-loss-hardening, design section 1).
    //   Not last: set lap fields, clock stop, GPS off, halftime start, stats
    //             endPeriod -> Halftime. No addLap: Period k's lap stays open
    //             through Halftime and is closed at the next kickoff
    //             (_nextPeriod), or by save() if the app exits in Halftime,
    //             so the FIT file never has an empty extra lap.
    //   Last:     clock stop, set lap fields, stats endPeriod, then
    //             _enterSummary(FINISHED), which stops the Session timer. No
    //             addLap: save() closes the final lap, so a later Resume
    //             (Req 6.8) needs no lap boundary undone.
    //   FullTime: the 2nd ET Half, or the last regulation half with Knockout
    //             on at this moment (Req 1.1, 1.9, 1.11): _endToFullTime.
    // Knockout off keeps the Last outcome exactly as before (Req 1.10).
    function onEndHalfConfirmed() as Void {
        if (!_allowed(MatchState.END_HALF)) {
            return;
        }
        var halfLen = periodLengthMin();   // Period Length (Req 2.5)
        var p = _period;
        var n = _settings.numPeriods();
        if (Periods.isLastEt(p, n) || (Periods.isLastRegulation(p, n) && _settings.knockout())) {
            _endToFullTime();
        } else if (Periods.isLastRegulation(p, n)) {
            _clock.stop();
            _setLapFields();
            var m = _met.read();
            _stats.endPeriod(m, _clock.valueMs(), halfLen);
            _freezeElapsed(m);
            _enterSummary(MatchState.FINISHED);
        } else {
            // p < n (Halftime) or p == n + 1 (ET Halftime).
            _setLapFields();
            _clock.stop();
            _gpsDisable();
            _halftimeStartMs = _time.nowMs();
            _stats.endPeriod(_met.read(), _clock.valueMs(), halfLen);
            _setState(MatchState.HALFTIME);
        }
    }

    // End match chosen in the Full-Time Decision (Req 1.3): the last Period
    // already ended at End half, so this only freezes Elapsed and goes to
    // Summary(FINISHED), stopping the Session timer. A later Resume reopens
    // the Period (Req 7.6). onEndMatchConfirmed() dispatches here in FULL_TIME.
    function onFullTimeEndMatch() as Void {
        if (_state != MatchState.FULL_TIME || !_allowed(MatchState.END_MATCH)) {
            return;
        }
        _freezeElapsed(_met.read());
        _enterSummary(MatchState.FINISHED);
    }

    // "Extra time" in the Full-Time Decision (Req 1.4): only after the last
    // regulation half (p == n); ignored after the 2nd ET Half. Enters the ET
    // Break (HALFTIME with p == n). No recorder or GPS call apart from the
    // knockout fields (et_length now carries the ET Length).
    function onExtraTimeChosen() as Void {
        if (!_allowed(MatchState.EXTRA_TIME)
                || !Periods.isLastRegulation(_period, _settings.numPeriods())) {
            return;
        }
        _etPlayed = true;
        _halftimeStartMs = _time.nowMs();
        _halftimeHeldMs = 0;
        _pushKnockoutFields();
        _setState(MatchState.HALFTIME);
    }

    // "Penalties" in the Full-Time Decision (Req 1.5). Starts an empty
    // Shootout. No recorder or GPS call (Req 5.9).
    function onPenaltiesChosen() as Void {
        if (!_allowed(MatchState.PENALTIES)) {
            return;
        }
        _shootout = new Shootout();
        _setState(MatchState.SHOOTOUT);
    }

    // Shootout tap (Req 5.2, 5.4, 5.7, 6.1): ignored while locked (Req 5.10)
    // and when the team already has 30 Kicks. Short vibration per Kick; the
    // decided alert fires on each undecided-to-decided change. pen_home /
    // pen_away are written live. The state never changes.
    function onKick(home as Boolean, scored as Boolean) as Void {
        var sh = _shootout;
        if (sh == null || _locked || !_allowed(MatchState.KICK)) {
            return;
        }
        var wasDecided = sh.isDecided();
        if (!sh.add(home, scored)) {
            return;
        }
        _alr.goalTick();
        _afterKickChange(sh, wasDecided);
    }

    // "Undo kick" from the Match Menu (Req 5.5, 5.6, 6.3): removes the most
    // recent Kick. Returns false (the UI shows "No kicks") when there is no
    // Kick. Same decided-change check as onKick, so undoing out of and back
    // into a Decided Shootout fires the alert again. Like onUndoGoal it is
    // not gated by the lock (the Match Menu is reachable only unlocked).
    function onUndoKick() as Boolean {
        var sh = _shootout;
        if (sh == null || !_allowed(MatchState.UNDO_KICK)) {
            return false;
        }
        var wasDecided = sh.isDecided();
        if (!sh.undo()) {
            return false;
        }
        _afterKickChange(sh, wasDecided);
        return true;
    }

    // "End shootout?" confirmed (button, also when locked, or Match Menu;
    // Req 6.4, 6.5, 6.7): freeze Elapsed, write the final Shootout Score,
    // Summary(ENDED_AT_SHOOTOUT), which stops the Session timer. GPS is
    // already off.
    function onEndShootoutConfirmed() as Void {
        if (!_allowed(MatchState.END_SHOOTOUT)) {
            return;
        }
        _freezeElapsed(_met.read());
        _pushKnockoutFields();
        _enterSummary(MatchState.ENDED_AT_SHOOTOUT);
    }

    // End Match confirmed from the Match Menu in Halftime (Req 1.6, 7.8). Period k
    // has already ended at End Half (lap fields set, clock frozen, stats
    // closed, GPS off) and lap k is still open, so this only freezes the
    // halftime timer and goes to Summary(ENDED_AT_HALFTIME), which stops the
    // Session timer. Save then closes exactly k laps. GPS stays off.
    // In FULL_TIME it dispatches to onFullTimeEndMatch (one End match call
    // for the UI).
    function onEndMatchConfirmed() as Void {
        if (!_allowed(MatchState.END_MATCH)) {
            return;
        }
        if (_state == MatchState.FULL_TIME) {
            onFullTimeEndMatch();
            return;
        }
        _halftimeHeldMs = halftimeMs();
        _halftimeStartMs = null;
        _freezeElapsed(_met.read());
        _enterSummary(MatchState.ENDED_AT_HALFTIME);
    }

    // Resume from the Save menu (Req 6.7, 6.8).
    //   STOPPED:  the Period never ended and the clock kept running; start().
    //   FINISHED: clock start() without reset (continues from the frozen value),
    //             stats reopen() (same record), start(); no lap is added.
    //   ENDED_AT_HALFTIME: back to Halftime after Period k (Req 6.10). The
    //             Session timer starts again (it runs in every Break); GPS
    //             stays off; the halftime timer continues from its value at
    //             End Match. If Number of Periods was lowered to k meanwhile,
    //             it is raised to k + 1 so Halftime's minimum (minNumPeriods)
    //             still holds.
    function onResumeChosen() as Void {
        if (!_allowed(MatchState.RESUME)) {
            return;
        }
        _clearFrozenElapsed();
        if (_endReason == MatchState.ENDED_AT_HALFTIME) {
            _halftimeStartMs = _time.nowMs() - _halftimeHeldMs;
            _halftimeHeldMs = 0;
            _endReason = null;
            // In the ET Break / ET Halftime Number of Periods is frozen
            // (Req 11.8), so no raise.
            if (!_etPlayed && _settings.numPeriods() <= _period) {
                _settings.setNumPeriods(_period + 1, _period + 1);
                _pushSessionFields();
            }
            _rec.start();
            _setState(MatchState.HALFTIME);
            return;
        }
        // Back to the Shootout with every Kick kept (Req 7.8). The Session
        // timer starts again; GPS stays off.
        if (_endReason == MatchState.ENDED_AT_SHOOTOUT) {
            _endReason = null;
            _rec.start();
            _setState(MatchState.SHOOTOUT);
            return;
        }
        if (_endReason == MatchState.FINISHED) {
            _clock.start();
            _stats.reopen();
            // After End match in FULL_TIME GPS is off; turn it back on for
            // the reopened Period (Req 7.6). Knockout off: _gpsOff is false
            // here, so the calls are unchanged.
            if (_gpsOff) {
                _gpsEnable();
            }
        }
        _rec.start();
        _endReason = null;
        _setState(MatchState.PLAYING);
    }

    // Save (Req 6.5): final lap and session fields, save(). On success GPS off
    // and back to PreMatch; on failure the state stays SAVE_MENU and the UI
    // shows "Save failed" (design: Error Handling). Returns false on failure.
    function onSaveChosen() as Boolean {
        if (!_allowed(MatchState.SAVE)) {
            return false;
        }
        _setLapFields();
        _pushSessionFields();
        _pushKnockoutFields();
        if (!_rec.save()) {
            _logError("save failed");
            _notifyUpdate();
            return false;
        }
        _gps.disable();
        _resetMatch();
        _setState(MatchState.PRE_MATCH);
        return true;
    }

    // Discard confirmed (Req 6.6): discard(); same success/failure pattern as
    // Save ("Discard failed" toast on false).
    function onDiscardConfirmed() as Boolean {
        if (!_allowed(MatchState.DISCARD)) {
            return false;
        }
        if (!_rec.discard()) {
            _logError("discard failed");
            _notifyUpdate();
            return false;
        }
        _gps.disable();
        _resetMatch();
        _setState(MatchState.PRE_MATCH);
        return true;
    }

    // 1 Hz tick (design: "One 1 Hz Timer.Timer"). Runs in every state:
    //   1. read metrics (kept for snapshot());
    //   2. end-of-half alert at the Period Length: once per crossing while the
    //      clock runs, paused or not (Req 4.2, 2.6); applyHalfLength (Regulation
    //      Period) and applyEtLength (ET Half) re-arm it;
    //   3. live lap and session values (RecorderPort.refreshLive) in a Session;
    //   4. per-Period stats sample, counted only On pitch, i.e. in Playing
    //      (Req 2.3, 5.2);
    //   5. update callback.
    function tick() as Void {
        var m = _met.read();
        _snapshot = m;
        if (_clock.isRunning() && !_alertFired
                && _clock.valueMs() >= periodLengthMs()) {
            _alertFired = true;
            _alertCount++;
            _alr.endOfHalf();
        }
        _refreshLive();
        _stats.sample(m, _state == MatchState.PLAYING);
        _notifyUpdate();
    }

    // Lock (Req 7.4, 5.11): valid in Playing, Paused, Halftime and Shootout;
    // turning it on in any other state is ignored. Unlocking is always allowed.
    function setLocked(on as Boolean) as Void {
        if (on && _state != MatchState.PLAYING && _state != MatchState.PAUSED
                && _state != MatchState.HALFTIME && _state != MatchState.SHOOTOUT) {
            return;
        }
        _locked = on;
        _notifyUpdate();
    }

    // Goal tap on the primary Data Page (Req 12.2, 12.3, 12.5, 12.7): only in a
    // Period (Playing/Paused), only if score tracking was on at match start
    // (_score != null) and only while unlocked (Req 7.4). Adds the goal, gives
    // the short vibration and writes the new scores to the session fields.
    function onGoal(home as Boolean) as Void {
        var sc = _score;
        if (sc == null || _locked || !_allowed(MatchState.GOAL)) {
            return;
        }
        sc.addGoal(home);
        _alr.goalTick();
        _pushSessionFields();
        _notifyUpdate();
    }

    // "Undo Goal" from the Match Menu (Req 12.4, 12.5): removes the most recent
    // goal and writes the new scores. Returns false (the UI shows "No goals")
    // when there is nothing to undo, score tracking is off for this Match or
    // the state has no Period. Not gated by the lock: the design gates only
    // taps, swipes and back, and the Match Menu is reachable only unlocked
    // (hold while locked unlocks instead).
    function onUndoGoal() as Boolean {
        var sc = _score;
        if (sc == null || !_allowed(MatchState.UNDO)) {
            return false;
        }
        if (!sc.undo()) {
            return false;
        }
        _pushSessionFields();
        _notifyUpdate();
        return true;
    }

    // App stopped by the system (design: Error Handling, onStop). If a Session
    // exists, keep the match: final fields, stop(), save(). Then GPS off.
    // In Halftime after Period k (or Summary/SaveMenu after End Match),
    // save() closes lap k, so exactly k laps.
    // No callbacks: the UI is going away.
    function onAppExit() as Void {
        if (_inSession()) {
            Log.w("MatchController", "app exit mid-match, saving");
            _setLapFields();
            _pushSessionFields();
            _pushKnockoutFields();   // also in FULL_TIME and SHOOTOUT
            _rec.stop();
            if (!_rec.save()) {
                _logError("save on exit failed");
            }
            _resetMatch();
            _state = MatchState.PRE_MATCH;
        }
        _gps.disable();
    }

    // ---- Settings during a Match (Req 8.5) -----------------------------------

    // Half Length applies to the current and later Regulation Periods. In a
    // Regulation Period a value above the current clock re-arms the
    // end-of-half alert (Property 6); in an ET Half the ET Length rules the
    // alert. A Half Length below the ET Length also lowers the ET Length
    // (SettingsModel): during an ET Half the lowered length applies at once
    // with applyEtLength's re-arm rule, and the knockout fields are pushed.
    // During a Match the session fields are pushed. Returns the SettingsModel
    // result.
    function applyHalfLength(v as Object?) as Boolean {
        var et = _settings.etLength();
        if (!_settings.setHalfLength(v)) {
            return false;
        }
        if (!Periods.isEt(_period, _settings.numPeriods())
                && _settings.halfLength() * 60000 > _clock.valueMs()) {
            _alertFired = false;
        }
        if (_settings.etLength() != et) {
            if (_inEtHalf() && _settings.etLength() * 60000 > _clock.valueMs()) {
                _alertFired = false;
            }
            _pushKnockoutFields();
        }
        _afterSettingChange();
        return true;
    }

    // ET Length applies to the current ET Half (if any) and later ET Halves
    // (Req 3.6). While an ET Half is in progress, a value above the current
    // clock re-arms the end-of-half alert (same rule as applyHalfLength).
    // Session fields are not pushed: half_length is unchanged. et_length is a
    // knockout field, pushed only when this Session has the knockout fields.
    // Returns the SettingsModel result.
    function applyEtLength(v as Object?) as Boolean {
        if (!_settings.setEtLength(v)) {
            return false;
        }
        if (_inEtHalf() && _settings.etLength() * 60000 > _clock.valueMs()) {
            _alertFired = false;
        }
        _pushKnockoutFields();
        _notifyUpdate();
        return true;
    }

    // Knockout toggle (Req 3.8, 1.11). Read at the end of the Last Regulation
    // Half; the FIT field set was fixed at kickoff, so nothing is pushed.
    function applyKnockout(v as Boolean) as Boolean {
        var ok = _settings.setKnockout(v);
        _notifyUpdate();
        return ok;
    }

    // Number of Periods, never below minNumPeriods(). Frozen once Extra time
    // was chosen and in FULL_TIME / SHOOTOUT (Req 11.8), so the Break kind
    // derived from (p, n) stays valid.
    function applyNumPeriods(v as Object?) as Boolean {
        if (_etPlayed || _state == MatchState.FULL_TIME || _state == MatchState.SHOOTOUT) {
            return false;
        }
        if (!_settings.setNumPeriods(v, minNumPeriods())) {
            return false;
        }
        _afterSettingChange();
        return true;
    }

    // Position (Req 11.3-11.5): during a Match only the session `position`
    // field is rewritten (0 = None); nothing else reads it.
    function applyPosition(v as Object?) as Boolean {
        if (!_settings.setPosition(v)) {
            return false;
        }
        _afterSettingChange();
        return true;
    }

    // Score tracking toggle (Req 8.7). Takes effect at the next Match
    // (Assumption 9): the current Match keeps its ScoreTracker (or lack of one)
    // and its FIT field set, so nothing is pushed.
    function applyScoreEnabled(v as Boolean) as Boolean {
        var ok = _settings.setScoreEnabled(v);
        _notifyUpdate();
        return ok;
    }
    // Count-down Match Clock display (Req 8.8): display only, applies at
    // once; no session fields and no match-logic effect.
    function applyClockDown(v as Boolean) as Boolean {
        var ok = _settings.setClockDown(v);
        _notifyUpdate();
        return ok;
    }

    // ---- Read model ----------------------------------------------------------

    function getState() as MatchState.Id {
        return _state;
    }

    // Number of Periods setting (read-only, for Period names in the UI).
    function numPeriods() as Number {
        return _settings.numPeriods();
    }
    function getPeriod() as Number {
        return _period;
    }

    // True when the current Period is the last regulation half, so End Half
    // goes to Summary(FINISHED) and the UI says full time (Req 2.4, 2.5).
    // Read when a banner or prompt opens, so a mid-match Number of Periods
    // change is honoured.
    function isLastPeriod() as Boolean {
        return MatchState.isLastPeriod(_period, _settings.numPeriods());
    }

    function endReason() as MatchState.EndReason? {
        return _endReason;
    }

    // Number of end-of-half alerts fired since the app started (one per
    // AlertPort.endOfHalf call). Never reset, so the UI can show a banner once
    // per alert by remembering the last value it saw (Toast.halfTimeIfDue).
    function alertCount() as Number {
        return _alertCount;
    }
    function clockMs() as Number {
        return _clock.valueMs();
    }

    // Period Length in minutes (Req 2.5): the ET Length in an ET Half, the
    // Half Length otherwise (Regulation Periods, and PreMatch with Period 0).
    function periodLengthMin() as Number {
        return Periods.lengthMin(_period, _settings.numPeriods(), _settings.halfLength(),
            _settings.etLength());
    }
    function periodLengthMs() as Number {
        return periodLengthMin() * 60000;
    }

    // True in Playing once the Match Clock has reached the Period Length (the
    // half is due). The UI then turns the button into the Pause / End Half
    // prompt instead of pausing straight away (Req 7.1, 7.7).
    function endHalfDue() as Boolean {
        return _state == MatchState.PLAYING && _clock.valueMs() >= periodLengthMs();
    }

    // max(0, clock - Period Length) with the current Period Length (Req 2.4,
    // 2.7, 4.3).
    function stoppageMs() as Number {
        return _clock.stoppageMs(periodLengthMin());
    }

    // Playing Time of the open Period, or of the last closed one in Halftime /
    // Summary(FINISHED); 0 in PreMatch. Clamped to the Period's clock.
    function periodPlayingMs() as Number {
        return _stats.current(_met.read(), _clock.valueMs()).playingMs;
    }

    // Whole-match Playing Time: sum of the per-Period playingMs (closed records
    // plus the open Period's live value, not counting a reopened record twice),
    // so it always equals the sum shown on the Summary Period pages. Null in
    // PreMatch (no Match).
    function totalPlayingMs() as Number? {
        if (!_inSession()) {
            return null;
        }
        var all = periodStats();
        var sum = 0;
        for (var i = 0; i < all.size(); i++) {
            sum += all[i].playingMs;
        }
        return sum;
    }

    // Sideline time of the open Period, or of the last closed one in Halftime /
    // Summary(FINISHED); 0 in PreMatch. Mirrors periodPlayingMs().
    function periodSidelineMs() as Number {
        return _stats.current(_met.read(), _clock.valueMs()).sidelineMs;
    }

    // Whole-match Sideline time: sum of the per-Period sidelineMs, as for
    // totalPlayingMs(). Null in PreMatch (no Match).
    function totalSidelineMs() as Number? {
        if (!_inSession()) {
            return null;
        }
        var all = periodStats();
        var sum = 0;
        for (var i = 0; i < all.size(); i++) {
            sum += all[i].sidelineMs;
        }
        return sum;
    }

    // Halftime duration (now - halftime start); 0 outside Halftime.
    function halftimeMs() as Number {
        var t = _halftimeStartMs;
        return (_state == MatchState.HALFTIME && t != null) ? _time.nowMs() - t : 0;
    }

    // Session elapsed time for the Summary Screen (Req 6.11, 2.8): in Summary /
    // SaveMenu after any end path (STOPPED, FINISHED, ENDED_AT_HALFTIME,
    // ENDED_AT_SHOOTOUT), the value read
    // when the Match ended (frozen; the Session's wall-clock elapsed keeps
    // growing until Save). Otherwise the live snapshot().elapsedTimeMs.
    function summaryElapsedMs() as Number? {
        if (_elapsedFrozen && (_state == MatchState.SUMMARY || _state == MatchState.SAVE_MENU)) {
            return _frozenElapsedMs;
        }
        return _snapshot.elapsedTimeMs;
    }
    // Metrics read on the last tick (all null before the first tick).
    function snapshot() as MetricsSnapshot {
        return _snapshot;
    }

    // Every Period played, oldest first: the closed records, plus the open
    // Period's live stats (with its current stoppage) when one is open. After
    // a Resume from FINISHED the live stats replace the reopened last record.
    function periodStats() as Array<PeriodStats> {
        return _allStats(_stats.isOpen() ? _met.read() : _snapshot);
    }

    // periodStats() with the metrics snapshot m for the open Period's live
    // record. The time values (playingMs, sidelineMs) do not depend on m.
    private function _allStats(m as MetricsSnapshot) as Array<PeriodStats> {
        var recs = _stats.records();
        var out = [] as Array<PeriodStats>;
        var n = recs.size();
        var live = null;
        if (_stats.isOpen()) {
            var cur = _stats.current(m, _clock.valueMs());
            cur.stoppageMs = stoppageMs();
            if (n > 0 && recs[n - 1].period == cur.period) {
                n -= 1;   // reopened record
            }
            live = cur;
        }
        for (var i = 0; i < n; i++) {
            out.add(recs[i]);
        }
        if (live != null) {
            out.add(live);
        }
        return out;
    }

    function isLocked() as Boolean {
        return _locked;
    }

    // This Match's score (null if score tracking was off at match start, or in
    // PreMatch). Views show score elements iff scoreEnabled() (Req 12.1, 12.6,
    // 12.7); this is not the setting, which may have changed mid-match.
    function score() as ScoreTracker? {
        return _score;
    }

    function scoreEnabled() as Boolean {
        return _score != null;
    }

    function homeScore() as Number? {
        var sc = _score;
        return sc != null ? sc.home() : null;
    }

    function awayScore() as Number? {
        var sc = _score;
        return sc != null ? sc.away() : null;
    }

    // True if the last start attempt failed ("Can't start").
    function startFailed() as Boolean {
        return _startFailed;
    }

    // True once Extra time was chosen in this Match.
    function etPlayed() as Boolean {
        return _etPlayed;
    }

    // This Match's Shootout, or null if no Shootout was started.
    function shootout() as Shootout? {
        return _shootout;
    }

    // Number of undecided-to-decided Shootout changes since the app started
    // (one AlertPort.shootoutDecided call each). Never reset.
    function decidedCount() as Number {
        return _decidedCount;
    }

    // True in FULL_TIME after the last regulation half (p == n): the
    // Full-Time Decision lists "Extra time" (Req 1.2, 1.9).
    function offersExtraTime() as Boolean {
        return _state == MatchState.FULL_TIME
            && Periods.isLastRegulation(_period, _settings.numPeriods());
    }

    // Break kind for the Break screen: BREAK_FULL_TIME in FULL_TIME, else the
    // kind after the last completed Period (meaningful in HALFTIME).
    function breakKind() as Periods.BreakKind {
        if (_state == MatchState.FULL_TIME) {
            return Periods.BREAK_FULL_TIME;
        }
        return Periods.breakKind(_period, _settings.numPeriods());
    }

    // Lowest Number of Periods the Settings menu may offer (Req 8.5): the
    // current Period in Playing/Paused/FullTime/Shootout/Summary/SaveMenu,
    // the next one in Halftime (Period k has ended; design Assumption 8), 1
    // in PreMatch. applyNumPeriods rejects every change in FullTime, Shootout
    // and after Extra time anyway.
    function minNumPeriods() as Number {
        switch (_state) {
            case MatchState.PLAYING:
            case MatchState.PAUSED:
            case MatchState.FULL_TIME:
            case MatchState.SHOOTOUT:
            case MatchState.SUMMARY:
            case MatchState.SAVE_MENU:
                return _period;
            case MatchState.HALFTIME:
                return _period + 1;
        }
        return 1;
    }

    // ---- Transitions ---------------------------------------------------------

    // PreMatch -> Playing (Req 1.2, 1.5, 9.1): create, session fields, start,
    // Period 1, clock reset+start, GPS on, stats beginPeriod. GPS has no say in
    // whether the Match starts (Req 1.5). If create() fails, nothing else runs:
    // state stays PreMatch, GPS stays as it was, startFailed() is true.
    private function _startMatch() as Void {
        var scoreOn = _settings.scoreEnabled();
        var koOn = _settings.knockout();   // Knockout At Kickoff (Req 8.2, 8.3)
        var spec = new FieldSpec(scoreOn, koOn);
        if (!_rec.create(spec)) {
            _startFailed = true;
            _logError("create failed");
            _notifyUpdate();
            return;
        }
        _startFailed = false;
        _fieldSpec = spec;
        _score = scoreOn ? new ScoreTracker() : null;
        _endReason = null;
        _locked = false;
        _halftimeStartMs = null;
        _halftimeHeldMs = 0;
        _koFields = koOn;
        _etPlayed = false;
        _shootout = null;
        _pushSessionFields();
        _pushKnockoutFields();   // (0, 255, 255); no call with Knockout off
        _rec.start();
        _period = 1;
        _clock.reset();
        _clock.start();
        _alertFired = false;
        _gpsEnable();
        _stats.beginPeriod(_period, _met.read());
        _setState(MatchState.PLAYING);
    }

    // Playing -> Paused (Sideline switch, Req 2.1, 9.2): Sideline cue; the
    // clock and the Session timer keep running. No recorder call.
    private function _pause() as Void {
        _alr.sideline(true);
        _setState(MatchState.PAUSED);
    }

    // Paused -> Playing (Req 2.6, 2.8, 9.2): Sideline-off cue. No recorder call.
    private function _resume() as Void {
        _alr.sideline(false);
        _setState(MatchState.PLAYING);
    }

    // Halftime -> Playing (Req 4.7): close Period k's lap first (lap fields from
    // Period k and its frozen clock, then addLap()), and only then Period+1,
    // clock reset+start, alert re-armed, GPS on, stats beginPeriod. The
    // Session timer runs through Halftime, so lap k's elapsed and timer time
    // both include the halftime break.
    private function _nextPeriod() as Void {
        _setLapFields();   // reads _period and stoppageMs() before the increment/reset
        _rec.addLap();
        _period += 1;
        _clock.reset();
        _clock.start();
        _alertFired = false;
        _halftimeStartMs = null;
        _gpsEnable();
        _stats.beginPeriod(_period, _met.read());
        _setState(MatchState.PLAYING);
    }

    // Every Summary entry (STOPPED, FINISHED, ENDED_AT_HALFTIME,
    // ENDED_AT_SHOOTOUT): stop both stopwatches at this instant, write the
    // final live values while the Session timer still runs, then stop the
    // Session timer (its only stop apart from onAppExit) and enter Summary.
    private function _enterSummary(reason as MatchState.EndReason) as Void {
        _endReason = reason;
        _locked = false;
        _track(MatchState.SUMMARY);
        _refreshLive();
        _rec.stop();
        _setState(MatchState.SUMMARY);
    }

    // Live lap and session values (RecorderPort.refreshLive, FIT fields 0, 1
    // and 10 to 13) while a Session exists: Period, Stoppage Time, the open
    // (or last closed) Period's Playing Time and Sideline time, and the Match
    // totals, in seconds. One stats pass over the last tick's snapshot: the
    // time values do not depend on the metrics, so no extra metrics read.
    // The last entry of the pass is the record periodPlayingMs() and
    // periodSidelineMs() read; the sums equal totalPlayingMs() and
    // totalSidelineMs().
    private function _refreshLive() as Void {
        if (!_inSession()) {
            return;
        }
        var all = _allStats(_snapshot);
        var n = all.size();
        var lapPlay = 0;
        var lapSide = 0;
        var totPlay = 0;
        var totSide = 0;
        for (var i = 0; i < n; i++) {
            totPlay += all[i].playingMs;
            totSide += all[i].sidelineMs;
        }
        if (n > 0) {
            lapPlay = all[n - 1].playingMs;
            lapSide = all[n - 1].sidelineMs;
        }
        _rec.refreshLive(_period, FitSchema.stoppageSec(stoppageMs()),
            FitSchema.secU16(lapPlay), FitSchema.secU16(lapSide),
            FitSchema.secU16(totPlay), FitSchema.secU16(totSide));
    }

    // Summary -> SaveMenu (Req 6.4). No port calls.
    private function _leaveSummary() as Void {
        _setState(MatchState.SAVE_MENU);
    }

    // ---- Helpers -------------------------------------------------------------

    // A Session exists from a successful create() until Save, Discard or exit.
    private function _inSession() as Boolean {
        return _fieldSpec != null;
    }

    // An ET Half is in progress: Playing or Paused with Period > Number of
    // Periods (Req 3.6).
    private function _inEtHalf() as Boolean {
        return (_state == MatchState.PLAYING || _state == MatchState.PAUSED)
            && Periods.isEt(_period, _settings.numPeriods());
    }

    // Lap fields for the lap being closed: current Period and its Stoppage Time
    // (FIT stoppage_time, seconds), then the live values, so every addLap()
    // and save() closes the lap with current time fields. Callers that also
    // change the Period or reset the clock (_nextPeriod) call this first.
    private function _setLapFields() as Void {
        _rec.setLapFields(_period, FitSchema.stoppageSec(stoppageMs()));
        _refreshLive();
    }

    // Back to the PreMatch values (state itself is set by the caller): no
    // Session, Period 0, clock 0, flags cleared (lock cleared, Req 7.4), fresh
    // per-Period stats for the next Match.
    private function _resetMatch() as Void {
        _fieldSpec = null;
        _score = null;
        _period = 0;
        _endReason = null;
        _locked = false;
        _halftimeStartMs = null;
        _halftimeHeldMs = 0;
        _clearFrozenElapsed();
        _alertFired = false;
        _clock.reset();
        _stats = new PeriodStatsAccumulator(_time);
        _koFields = false;
        _etPlayed = false;
        _shootout = null;
        _gpsOff = false;
    }

    // Period ends at the last regulation half with Knockout on, or at the 2nd
    // ET Half (Req 1.1, 1.8, 1.9): clock stop, lap fields, stats endPeriod,
    // GPS off -> FULL_TIME. The Session timer keeps running. No addLap: lap p
    // stays open (as in Halftime) and is closed by the next kickoff (Extra
    // time) or by save(). _halftimeStartMs is not set: the FULL TIME screen
    // has no Break duration.
    private function _endToFullTime() as Void {
        _clock.stop();
        _setLapFields();
        _stats.endPeriod(_met.read(), _clock.valueMs(), periodLengthMin());
        _gpsDisable();
        _setState(MatchState.FULL_TIME);
    }

    // In-match GPS switches; they track _gpsOff and make exactly one port call.
    private function _gpsEnable() as Void {
        _gps.enable();
        _gpsOff = false;
    }
    private function _gpsDisable() as Void {
        _gps.disable();
        _gpsOff = true;
    }

    // Knockout session fields (et_length, pen_home, pen_away), only when this
    // Session has them (Knockout At Kickoff). No call otherwise, so a
    // Knockout-off Match makes today's recorder calls (Property 9).
    private function _pushKnockoutFields() as Void {
        if (!_koFields) {
            return;
        }
        var sh = _shootout;
        _rec.setKnockoutFields(_etPlayed ? _settings.etLength() : 0,
            sh != null ? sh.score(true) : FitSchema.PEN_NOT_PLAYED,
            sh != null ? sh.score(false) : FitSchema.PEN_NOT_PLAYED);
    }

    // After an accepted Kick or Undo kick: the decided alert on an
    // undecided-to-decided change (Req 6.1, 6.3), the live pen fields, then
    // the update callback.
    private function _afterKickChange(sh as Shootout, wasDecided as Boolean) as Void {
        if (!wasDecided && sh.isDecided()) {
            _decidedCount++;
            _alr.shootoutDecided();
        }
        _pushKnockoutFields();
        _notifyUpdate();
    }

    private function _freezeElapsed(m as MetricsSnapshot) as Void {
        _elapsedFrozen = true;
        _frozenElapsedMs = m.elapsedTimeMs;
    }
    private function _clearFrozenElapsed() as Void {
        _elapsedFrozen = false;
        _frozenElapsedMs = null;
    }
    // After an accepted settings change: during a Match the session fields carry
    // the new value (written at start and on change, FIT Schema).
    private function _afterSettingChange() as Void {
        if (_inSession()) {
            _pushSessionFields();
        }
        _notifyUpdate();
    }

    // Session-level FIT fields: half length, number of periods, position, and
    // the current score when score fields exist in this Session.
    private function _pushSessionFields() as Void {
        var sc = _score;
        _rec.setSessionFields(_settings.halfLength(), _settings.numPeriods(), _settings.position(),
            sc != null ? sc.home() : null, sc != null ? sc.away() : null);
    }

    private function _allowed(i as MatchState.Intent) as Boolean {
        if (MatchState.allows(_state, i)) {
            return true;
        }
        _logIgnored(i);
        return false;
    }

    // State changes last; then the router and the update callback run, and
    // in a Session the live values follow the new state.
    private function _setState(s as MatchState.Id) as Void {
        _track(s);
        var changed = s != _state;
        _state = s;
        if (changed) {
            var cb = _onStateChange;
            if (cb != null) {
                cb.invoke();
            }
        }
        _notifyUpdate();
        _refreshLive();
    }

    // Pitch and sideline stopwatches follow the state (design section 2):
    // On pitch = PLAYING, Sideline = PAUSED. Metrics are read only on an On
    // pitch edge (the odometer needs the distance there); otherwise the last
    // tick's snapshot is passed and setPhase ignores its distance.
    private function _track(s as MatchState.Id) as Void {
        var onPitch = s == MatchState.PLAYING;
        var m = (onPitch != _stats.onPitch()) ? _met.read() : _snapshot;
        _stats.setPhase(onPitch, s == MatchState.PAUSED, m);
    }

    private function _notifyUpdate() as Void {
        var cb = _onUpdate;
        if (cb != null) {
            cb.invoke();
        }
    }

    private function _logError(msg as String) as Void {
        Log.e("MatchController", msg);
    }

    // D/ lines exist only in debug builds (design: Error Handling, logging).
    (:debug)
    private function _logIgnored(i as MatchState.Intent) as Void {
        Log.d("MatchController", "intent " + i + " ignored in state " + _state);
    }

    (:release)
    private function _logIgnored(i as MatchState.Intent) as Void {
    }
}
