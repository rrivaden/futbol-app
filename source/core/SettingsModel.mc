import Toybox.Application;
import Toybox.Lang;

// Settings (design: "SettingsModel (core, uses KeyValueStore)" and "Settings
// (Application.Storage keys)"). The only path to storage for settings; the UI
// pre-filters values but is not trusted (defence in depth, Req 8.2).
//
// - load(): a missing, wrong-type or out-of-range stored value falls back to the
//   key's default (Req 4.1, 8.4, 11.2). The stored value is left as it is and is
//   overwritten on the next successful set. ET Length is then capped to the
//   loaded Half Length; only when the cap lowers it, load saves the capped
//   value (extra-time-and-penalties Req 3.4). That is the only write load can
//   make. If it fails, the capped value still applies for this run,
//   lastWriteFailed() is true (same rule as the setters; no toast is shown at
//   start, the UI reads the flag only after a setter) and the next load caps
//   and tries again.
// - Setters: validate with the static valid* functions; on rejection return false
//   and keep the previous value (Req 8.2). Otherwise update memory, then write to
//   the store (Req 8.3). If the write fails the value still applies for this run,
//   the setter returns true, and lastWriteFailed() is true so the UI can show the
//   "Not saved" toast (design: Error Handling).
class SettingsModel {
    const KEY_HALF_LEN = "halfLen";
    const KEY_NUM_PERIODS = "numPeriods";
    const KEY_POSITION = "position";
    const KEY_SCORE_ON = "scoreOn";
    const KEY_REMIND_OFF = "remindOff";
    const KEY_CLOCK_DOWN = "clockDown";
    const KEY_ET_LEN = "etLen";
    const KEY_KNOCKOUT = "knockout";

    const DEFAULT_HALF_LEN = 45;
    const DEFAULT_NUM_PERIODS = 2;
    const DEFAULT_POSITION = 0;      // 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD
    const DEFAULT_SCORE_ON = true;
    const DEFAULT_REMIND_OFF = false;
    const DEFAULT_CLOCK_DOWN = true;    // Match Clock display: false count up, true count down
    const DEFAULT_ET_LEN = 15;          // minutes per ET Half
    const DEFAULT_KNOCKOUT = false;

    private var _store as KeyValueStore;
    private var _halfLen as Number = DEFAULT_HALF_LEN;
    private var _numPeriods as Number = DEFAULT_NUM_PERIODS;
    private var _position as Number = DEFAULT_POSITION;
    private var _scoreOn as Boolean = DEFAULT_SCORE_ON;
    private var _remindOff as Boolean = DEFAULT_REMIND_OFF;
    private var _clockDown as Boolean = DEFAULT_CLOCK_DOWN;
    private var _etLen as Number = DEFAULT_ET_LEN;
    private var _knockout as Boolean = DEFAULT_KNOCKOUT;
    // Result of the most recent store write; unchanged by rejected setter calls
    // (no write is attempted for them).
    private var _lastWriteFailed as Boolean = false;

    // Starts with the defaults; call load() to read the store.
    function initialize(store as KeyValueStore) {
        _store = store;
    }

    // Reads every key; invalid or missing values give the default (Req 8.4, 11.2).
    // Writes etLen only if the ET Length is above the Half Length (capped and
    // saved); otherwise writes nothing.
    function load() as Void {
        var v = _read(KEY_HALF_LEN);
        _halfLen = validHalfLength(v) ? v as Number : DEFAULT_HALF_LEN;
        v = _read(KEY_NUM_PERIODS);
        _numPeriods = validNumPeriods(v, 1) ? v as Number : DEFAULT_NUM_PERIODS;
        v = _read(KEY_POSITION);
        _position = validPosition(v) ? v as Number : DEFAULT_POSITION;
        v = _read(KEY_SCORE_ON);
        _scoreOn = (v instanceof Boolean) ? v as Boolean : DEFAULT_SCORE_ON;
        v = _read(KEY_REMIND_OFF);
        _remindOff = (v instanceof Boolean) ? v as Boolean : DEFAULT_REMIND_OFF;
        v = _read(KEY_CLOCK_DOWN);
        _clockDown = (v instanceof Boolean) ? v as Boolean : DEFAULT_CLOCK_DOWN;
        v = _read(KEY_ET_LEN);
        _etLen = validEtLength(v, 60) ? v as Number : DEFAULT_ET_LEN;
        if (_etLen > _halfLen) {
            _etLen = _halfLen;
            _write(KEY_ET_LEN, _etLen);
        }
        v = _read(KEY_KNOCKOUT);
        _knockout = (v instanceof Boolean) ? v as Boolean : DEFAULT_KNOCKOUT;
    }

    function halfLength() as Number {
        return _halfLen;
    }

    // Req 8.1, 8.2, 8.5 (applies to the current and later Periods; the caller
    // reads halfLength() each time it needs it). ET Length never exceeds the
    // Half Length: a new Half Length below it lowers ET Length to the new Half
    // Length and saves it too. lastWriteFailed() is then true if either write
    // failed.
    function setHalfLength(v as Object?) as Boolean {
        if (!validHalfLength(v)) {
            return false;
        }
        _halfLen = v as Number;
        _write(KEY_HALF_LEN, _halfLen);
        if (_etLen > _halfLen) {
            var failed = _lastWriteFailed;
            _etLen = _halfLen;
            _write(KEY_ET_LEN, _etLen);
            _lastWriteFailed = failed || _lastWriteFailed;
        }
        return true;
    }

    function numPeriods() as Number {
        return _numPeriods;
    }

    // minAllowed is the current Period number during a Match (Req 8.5), or 1
    // before a Match; values below max(1, minAllowed) are rejected.
    function setNumPeriods(v as Object?, minAllowed as Number) as Boolean {
        if (!validNumPeriods(v, minAllowed)) {
            return false;
        }
        _numPeriods = v as Number;
        _write(KEY_NUM_PERIODS, _numPeriods);
        return true;
    }

    function position() as Number {
        return _position;
    }

    // Req 11.1: 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD.
    function setPosition(v as Object?) as Boolean {
        if (!validPosition(v)) {
            return false;
        }
        _position = v as Number;
        _write(KEY_POSITION, _position);
        return true;
    }

    function scoreEnabled() as Boolean {
        return _scoreOn;
    }

    // Req 8.7. Any Boolean is valid. A change during a Match takes effect at the
    // next Match (design: Assumption 9); that is the caller's concern.
    function setScoreEnabled(v as Boolean) as Boolean {
        _scoreOn = v;
        _write(KEY_SCORE_ON, _scoreOn);
        return true;
    }

    // Match Clock display mode (Req 8.8): display only, never affects match
    // logic or FIT data. Any Boolean is valid.
    function clockDown() as Boolean {
        return _clockDown;
    }
    function setClockDown(v as Boolean) as Boolean {
        _clockDown = v;
        _write(KEY_CLOCK_DOWN, _clockDown);
        return true;
    }

    // ET Length in minutes, 1..halfLength() (extra-time-and-penalties Req
    // 3.1-3.4). The caller reads etLength() each time it needs it.
    function etLength() as Number {
        return _etLen;
    }
    function setEtLength(v as Object?) as Boolean {
        if (!validEtLength(v, _halfLen)) {
            return false;
        }
        _etLen = v as Number;
        _write(KEY_ET_LEN, _etLen);
        return true;
    }

    // Knockout match (extra-time-and-penalties Req 3.8-3.10). Any Boolean is valid.
    function knockout() as Boolean {
        return _knockout;
    }
    function setKnockout(v as Boolean) as Boolean {
        _knockout = v;
        _write(KEY_KNOCKOUT, _knockout);
        return true;
    }

    function reminderDismissed() as Boolean {
        return _remindOff;
    }

    // Req 9.6: "Don't show again" for the Every-Second recording reminder.
    function dismissReminder() as Void {
        _remindOff = true;
        _write(KEY_REMIND_OFF, true);
    }

    // True if the most recent store write failed (for the "Not saved" toast).
    function lastWriteFailed() as Boolean {
        return _lastWriteFailed;
    }

    // v instanceof Number && 1 <= v <= 60
    static function validHalfLength(v as Object?) as Boolean {
        if (!(v instanceof Number)) {
            return false;
        }
        var n = v as Number;
        return n >= 1 && n <= 60;
    }

    // v instanceof Number && max(1, min) <= v <= 4
    static function validNumPeriods(v as Object?, min as Number) as Boolean {
        if (!(v instanceof Number)) {
            return false;
        }
        var n = v as Number;
        var lo = min > 1 ? min : 1;
        return n >= lo && n <= 4;
    }

    // v instanceof Number && 0 <= v <= 4
    static function validPosition(v as Object?) as Boolean {
        if (!(v instanceof Number)) {
            return false;
        }
        var n = v as Number;
        return n >= 0 && n <= 4;
    }

    // v instanceof Number && 1 <= v <= max (max is the Half Length)
    static function validEtLength(v as Object?, max as Number) as Boolean {
        if (!(v instanceof Number)) {
            return false;
        }
        var n = v as Number;
        return n >= 1 && n <= max;
    }

    // A store that throws is treated like a missing value.
    private function _read(k as String) as Application.PropertyValueType? {
        try {
            return _store.getValue(k);
        } catch (e) {
            return null;
        }
    }

    // A store that returns false or throws counts as a failed write.
    private function _write(k as String, v as Application.PropertyValueType) as Void {
        var ok = false;
        try {
            ok = _store.setValue(k, v);
        } catch (e) {
            ok = false;
        }
        _lastWriteFailed = !ok;
    }
}
