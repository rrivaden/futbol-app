import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.System;

// RecorderPort on device: one ActivityRecording.Session plus the FitSchema
// developer fields (design: "FitSchema (core constants) and SessionRecorder
// (platform)", FIT Schema). Thin: no match logic. Every device call is wrapped
// so a throw never reaches MatchController.
//
// FitSchema holds FIT protocol numbers; they are mapped here to the
// FitContributor enums explicitly. FitContributor.DATA_TYPE_UINT16 is 4, not the
// FIT base type number 132, so passing FitSchema values through would be wrong.
//
// Only lap and session fields are created; no record-level fields (Req 9.5).
class SessionRecorder extends RecorderPort {
    // Sport pair passed to createSession: the native Cardio profile
    // (Training / Cardio Training, FIT 10 / 26). The vivoactive 3 Music has no
    // soccer profile and records (7, 0) as Run (Req 2.15). Final after on-device
    // probe D5; the fallback is soccer (SPORT_SOCCER, SUB_SPORT_GENERIC = 7, 0)
    // per open question O1. Class constants, not globals.
    const SPORT = Activity.SPORT_TRAINING;
    const SUB_SPORT = Activity.SUB_SPORT_CARDIO_TRAINING;

    private var _session as ActivityRecording.Session? = null;
    // Indexed by FitSchema field id; null = field not created in this Session.
    private var _fields as Array<FitContributor.Field?> = new Array<FitContributor.Field?>[FitSchema.FIELD_COUNT];
    // Indexed by FitSchema field id: the last value written with setData in
    // this Session; null = never written (or the write threw).
    private var _last as Array<Number?> = new Array<Number?>[FitSchema.FIELD_COUNT];

    function initialize() {
        RecorderPort.initialize();
    }

    // createSession(SPORT, SUB_SPORT) then createField for each field in the spec, all
    // before start(). False on an unknown schema type, a null result or a throw;
    // a partly built Session is discarded so the next create() starts clean,
    // and if createSession returned a Session that then failed, one retry is
    // made before giving up.
    // Ids are created in ascending order, skipping those not in the spec
    // (FitSchema.inSpec), so score on / Knockout off gives 0..6 as before,
    // plus the time fields 10..13, which are in every spec.
    function create(spec as FieldSpec) as Boolean {
        var score = spec.scoreFields;
        var knockout = spec.knockoutFields;
        for (var id = 0; id < FitSchema.FIELD_COUNT; id++) {
            if (!FitSchema.inSpec(id, score, knockout)) {
                continue;
            }
            if (_dataType(FitSchema.TYPES[id]) == null || _mesgType(FitSchema.MESGS[id]) == null) {
                _logError("create: unknown FitSchema type for field " + id);
                return false;
            }
        }
        var count = _tryCreate(score, knockout);
        if (count == -1) {
            // A Session came back but a field could not be created: most likely
            // a leftover Session from a match that was neither saved nor
            // discarded (createSession returns it). _tryCreate discarded it, so
            // one more attempt gets a fresh Session (Req 2.10).
            _logError("create: retrying with a fresh session");
            count = _tryCreate(score, knockout);
        }
        if (count < 0) {
            return false;
        }
        _logDebug(count);
        return true;
    }

    // One createSession + createField pass. Returns the number of fields
    // created; -1 when a Session was returned but a field failed (null or
    // throw), after discarding it; -2 when no Session was returned.
    private function _tryCreate(score as Boolean, knockout as Boolean) as Number {
        _release();
        var count = 0;
        try {
            // Typed nullable: the API is declared non-null, but the null check is
            // kept as a guard (design: Error Handling, createSession/createField).
            var session = ActivityRecording.createSession({
                :name => "Soccer",
                :sport => SPORT,
                :subSport => SUB_SPORT
            }) as ActivityRecording.Session?;
            if (session == null) {
                _logError("create: createSession returned null");
                return -2;
            }
            _session = session;
            for (var id = 0; id < FitSchema.FIELD_COUNT; id++) {
                if (!FitSchema.inSpec(id, score, knockout)) {
                    continue;
                }
                var field = session.createField(FitSchema.NAMES[id], id,
                    _dataType(FitSchema.TYPES[id]) as FitContributor.DataType,
                    {:mesgType => _mesgType(FitSchema.MESGS[id]) as Number,
                     :units => FitSchema.UNITS[id]}) as FitContributor.Field?;
                if (field == null) {
                    _logError("create: createField returned null for " + FitSchema.NAMES[id]);
                    _abandon();
                    return -1;
                }
                _fields[id] = field;
                count++;
            }
        } catch (e instanceof Lang.Exception) {
            _logError("create: " + e.getErrorMessage());
            var hadSession = _session != null;
            _abandon();
            return hadSession ? -1 : -2;
        }
        return count;
    }

    function start() as Void {
        var s = _session;
        if (s == null) {
            _logError("start: no session");
            return;
        }
        try {
            if (!s.start()) {
                _logError("start returned false");
            }
        } catch (e instanceof Lang.Exception) {
            _logError("start: " + e.getErrorMessage());
        }
    }

    function stop() as Void {
        var s = _session;
        if (s == null) {
            _logError("stop: no session");
            return;
        }
        try {
            if (!s.stop()) {
                _logError("stop returned false");
            }
        } catch (e instanceof Lang.Exception) {
            _logError("stop: " + e.getErrorMessage());
        }
    }

    function addLap() as Void {
        var s = _session;
        if (s == null) {
            _logError("addLap: no session");
            return;
        }
        try {
            if (!s.addLap()) {
                _logError("addLap returned false");
            }
        } catch (e instanceof Lang.Exception) {
            _logError("addLap: " + e.getErrorMessage());
        }
    }

    // Values for the lap being closed by the next addLap() or save().
    // The final time fields (10..13) are not written here: MatchController's
    // _setLapFields() calls refreshLive() right after setLapFields(), so every
    // addLap() and save() (including onSaveChosen and onAppExit) closes the lap
    // and the session with current time values.
    function setLapFields(period as Number, stoppageSec as Number) as Void {
        _set(FitSchema.FIELD_PERIOD, period);
        _set(FitSchema.FIELD_STOPPAGE_TIME, stoppageSec);
    }

    // Keeps the open lap's and the session's values current, so a lap closed
    // by the device (auto-lap, firmware save) carries them too. Not a lap
    // boundary. Called on every tick, so only changed values reach setData.
    function refreshLive(period as Number, stoppageSec as Number, lapPlaySec as Number,
                         lapSideSec as Number, totalPlaySec as Number,
                         totalSideSec as Number) as Void {
        _setIfChanged(FitSchema.FIELD_PERIOD, period);
        _setIfChanged(FitSchema.FIELD_STOPPAGE_TIME, stoppageSec);
        _setIfChanged(FitSchema.FIELD_PLAYING_TIME, lapPlaySec);
        _setIfChanged(FitSchema.FIELD_SIDELINE_TIME, lapSideSec);
        _setIfChanged(FitSchema.FIELD_TOTAL_PLAYING_TIME, totalPlaySec);
        _setIfChanged(FitSchema.FIELD_TOTAL_SIDELINE_TIME, totalSideSec);
    }

    // Score fields exist only when the FieldSpec asked for them; null home/away
    // means score tracking is off and nothing is written for them.
    function setSessionFields(halfLen as Number, numPeriods as Number, position as Number,
                              home as Number?, away as Number?) as Void {
        _set(FitSchema.FIELD_HALF_LENGTH, halfLen);
        _set(FitSchema.FIELD_NUM_PERIODS, numPeriods);
        _set(FitSchema.FIELD_POSITION, position);
        if (home != null) {
            _set(FitSchema.FIELD_HOME_SCORE, home);
        }
        if (away != null) {
            _set(FitSchema.FIELD_AWAY_SCORE, away);
        }
    }

    // Knockout fields exist only when the FieldSpec asked for them at create();
    // otherwise _set skips them and nothing is written (Req 8.3).
    function setKnockoutFields(etLen as Number, penHome as Number, penAway as Number) as Void {
        _set(FitSchema.FIELD_ET_LENGTH, etLen);
        _set(FitSchema.FIELD_PEN_HOME, penHome);
        _set(FitSchema.FIELD_PEN_AWAY, penAway);
    }

    // Writes the FIT file (closing the final lap). References are dropped only
    // on success, so a failed save can be retried.
    function save() as Boolean {
        var s = _session;
        if (s == null) {
            _logError("save: no session");
            return false;
        }
        try {
            if (!s.save()) {
                _logError("save returned false");
                return false;
            }
        } catch (e instanceof Lang.Exception) {
            _logError("save: " + e.getErrorMessage());
            return false;
        }
        _release();
        return true;
    }

    function discard() as Boolean {
        var s = _session;
        if (s == null) {
            _logError("discard: no session");
            return false;
        }
        try {
            if (!s.discard()) {
                _logError("discard returned false");
                return false;
            }
        } catch (e instanceof Lang.Exception) {
            _logError("discard: " + e.getErrorMessage());
            return false;
        }
        _release();
        return true;
    }

    function isRecording() as Boolean {
        var s = _session;
        if (s == null) {
            return false;
        }
        try {
            return s.isRecording();
        } catch (e instanceof Lang.Exception) {
            _logError("isRecording: " + e.getErrorMessage());
            return false;
        }
    }

    // ---- Helpers -------------------------------------------------------------

    // FitSchema FIT base type number -> FitContributor.DataType; null if unknown.
    private function _dataType(t as Number) as FitContributor.DataType? {
        switch (t) {
            case FitSchema.TYPE_UINT8:
                return FitContributor.DATA_TYPE_UINT8;
            case FitSchema.TYPE_UINT16:
                return FitContributor.DATA_TYPE_UINT16;
        }
        return null;
    }

    // FitSchema FIT global message number -> FitContributor.MESG_TYPE_*; null if unknown.
    private function _mesgType(m as Number) as Number? {
        switch (m) {
            case FitSchema.MESG_LAP:
                return FitContributor.MESG_TYPE_LAP;
            case FitSchema.MESG_SESSION:
                return FitContributor.MESG_TYPE_SESSION;
        }
        return null;
    }

    // Always calls setData (explicit setters); the cache records the value
    // only when the write succeeded, so a failed write is retried.
    private function _set(id as Number, value as Number) as Void {
        var f = _fields[id];
        if (f == null) {
            return;
        }
        try {
            f.setData(value);
            _last[id] = value;
        } catch (e instanceof Lang.Exception) {
            _last[id] = null;
            _logError("setData " + FitSchema.NAMES[id] + ": " + e.getErrorMessage());
        }
    }

    // setData only when the value differs from the last one written.
    private function _setIfChanged(id as Number, value as Number) as Void {
        var last = _last[id];
        if (last != null && last == value) {
            return;
        }
        _set(id, value);
    }

    // Discard a Session that create() could not finish, then drop references.
    private function _abandon() as Void {
        var s = _session;
        if (s != null) {
            try {
                s.discard();
            } catch (e instanceof Lang.Exception) {
                _logError("create: discard of partial session: " + e.getErrorMessage());
            }
        }
        _release();
    }

    private function _release() as Void {
        _session = null;
        _fields = new Array<FitContributor.Field?>[FitSchema.FIELD_COUNT];
        _last = new Array<Number?>[FitSchema.FIELD_COUNT];
    }

    private function _logError(msg as String) as Void {
        Log.e("SessionRecorder", msg);
    }

    // D/ lines exist only in debug builds (design: Error Handling, logging).
    // The message is built here, so the release variant builds no string.
    (:debug)
    private function _logDebug(count as Number) as Void {
        Log.d("SessionRecorder", "created, " + count + " fields");
    }

    (:release)
    private function _logDebug(count as Number) as Void {
    }
}
