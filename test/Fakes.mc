import Toybox.Application;
import Toybox.Lang;

// Test fakes for the core ports (source/core/Ports.mc). All (:test), stripped
// from release builds. Typical wiring:
//   var time = new FakeTime(0);
//   var rec = new FakeRecorder(time);
//   var met = new FakeMetrics(rec);
// FakeMetrics.read() reports the recorder's Session timer, which advances with
// FakeTime only while the recorder is started (design: Correctness Properties).

// Manually advanced monotonic clock.
(:test)
class FakeTime extends TimeSource {
    var now as Number;

    function initialize(startMs as Number) {
        TimeSource.initialize();
        now = startMs;
    }

    function nowMs() as Number {
        return now;
    }

    function advance(ms as Number) as Void {
        now += ms;
    }
}

// Recorder fake: call log, started flag, Session timer accounting, lap/session
// field values and configurable create/save/discard failure.
(:test)
class FakeRecorder extends RecorderPort {
    // Configurable failures: the call is logged, returns false and changes nothing.
    var failCreate as Boolean = false;
    var failSave as Boolean = false;
    var failDiscard as Boolean = false;

    // Every port call in order: "create", "start", "stop", "addLap",
    // "setLapFields", "setSessionFields", "setKnockoutFields", "save", "discard".
    var calls as Array<String>;
    var started as Boolean = false;
    var recording as Boolean = false;
    var saved as Boolean = false;
    var discarded as Boolean = false;
    var createdFields as FieldSpec? = null;

    // Last values passed to setLapFields / setSessionFields (null until set).
    var lapPeriod as Number? = null;
    var lapStoppageSec as Number? = null;
    var halfLen as Number? = null;
    var numPeriods as Number? = null;
    var position as Number? = null;
    var home as Number? = null;
    var away as Number? = null;
    // Last values passed to setKnockoutFields (null until set).
    var etLen as Number? = null;
    var penHome as Number? = null;
    var penAway as Number? = null;
    // One [period, stoppageSec] entry per lap closed: on each addLap() and on a
    // successful save() (the final lap is closed by save, design: Lap marking).
    var closedLaps as Array<Array<Number?>>;

    // Live values from refreshLive (null until set). refreshLive is not a lap
    // boundary and is NOT appended to `calls`, so call-log assertions that do
    // not involve start / stop are unaffected (in-match-focus-loss-hardening).
    var livePeriod as Number? = null;
    var liveStopSec as Number? = null;
    var liveLapPlaySec as Number? = null;
    var liveLapSideSec as Number? = null;
    var liveTotalPlaySec as Number? = null;
    var liveTotalSideSec as Number? = null;
    var refreshCount as Number = 0;
    // One [liveLapPlaySec, liveLapSideSec] entry per lap closed (addLap and a
    // successful save), next to closedLaps.
    var closedLapTimes as Array<Array<Number?>>;

    // H-latch device model (test only, design Root cause 4): a lap value is
    // taken up only when it is set while the Session timer runs. Every lap the
    // device closes (addLap, save, externalLapClose) carries the values last
    // taken up: [period, stoppageSec, lapPlaySec, lapSideSec].
    var deviceLaps as Array<Array<Number?>>;
    private var _takenPeriod as Number? = null;
    private var _takenStopSec as Number? = null;
    private var _takenPlaySec as Number? = null;
    private var _takenSideSec as Number? = null;

    private var _time as FakeTime;
    private var _timerAccumMs as Number = 0;
    private var _startedAtMs as Number = 0;
    private var _createdAtMs as Number? = null;

    function initialize(time as FakeTime) {
        RecorderPort.initialize();
        _time = time;
        calls = [] as Array<String>;
        closedLaps = [] as Array<Array<Number?>>;
        closedLapTimes = [] as Array<Array<Number?>>;
        deviceLaps = [] as Array<Array<Number?>>;
    }

    function create(fields as FieldSpec) as Boolean {
        calls.add("create");
        if (failCreate) {
            return false;
        }
        createdFields = fields;
        recording = true;
        started = false;
        saved = false;
        discarded = false;
        _timerAccumMs = 0;
        _createdAtMs = _time.nowMs();
        _takenPeriod = null;
        _takenStopSec = null;
        _takenPlaySec = null;
        _takenSideSec = null;
        return true;
    }

    function start() as Void {
        calls.add("start");
        if (recording && !started) {
            started = true;
            _startedAtMs = _time.nowMs();
        }
    }

    function stop() as Void {
        calls.add("stop");
        _stopTimer();
    }

    function addLap() as Void {
        calls.add("addLap");
        closedLaps.add([lapPeriod, lapStoppageSec] as Array<Number?>);
        closedLapTimes.add([liveLapPlaySec, liveLapSideSec] as Array<Number?>);
        _deviceLapClose();
    }

    function setLapFields(period as Number, stoppageSec as Number) as Void {
        calls.add("setLapFields");
        lapPeriod = period;
        lapStoppageSec = stoppageSec;
        if (started) {
            _takenPeriod = period;
            _takenStopSec = stoppageSec;
        }
    }

    // Live lap and session values (not a lap boundary, not logged in calls).
    function refreshLive(period as Number, stoppageSec as Number, lapPlaySec as Number,
                         lapSideSec as Number, totalPlaySec as Number,
                         totalSideSec as Number) as Void {
        refreshCount++;
        livePeriod = period;
        liveStopSec = stoppageSec;
        liveLapPlaySec = lapPlaySec;
        liveLapSideSec = lapSideSec;
        liveTotalPlaySec = totalPlaySec;
        liveTotalSideSec = totalSideSec;
        if (started) {
            _takenPeriod = period;
            _takenStopSec = stoppageSec;
            _takenPlaySec = lapPlaySec;
            _takenSideSec = lapSideSec;
        }
    }

    // A lap closed by the device itself (Run auto-lap or firmware save), with
    // no app call (H-latch model). Ignored without a Session.
    function externalLapClose() as Void {
        if (recording) {
            _deviceLapClose();
        }
    }

    function setSessionFields(halfLen as Number, numPeriods as Number, position as Number,
                              home as Number?, away as Number?) as Void {
        calls.add("setSessionFields");
        self.halfLen = halfLen;
        self.numPeriods = numPeriods;
        self.position = position;
        self.home = home;
        self.away = away;
    }

    function setKnockoutFields(etLen as Number, penHome as Number, penAway as Number) as Void {
        calls.add("setKnockoutFields");
        self.etLen = etLen;
        self.penHome = penHome;
        self.penAway = penAway;
    }

    function save() as Boolean {
        calls.add("save");
        if (failSave || !recording) {
            return false;
        }
        _stopTimer();
        closedLaps.add([lapPeriod, lapStoppageSec] as Array<Number?>);
        closedLapTimes.add([liveLapPlaySec, liveLapSideSec] as Array<Number?>);
        _deviceLapClose();
        recording = false;
        saved = true;
        return true;
    }

    function discard() as Boolean {
        calls.add("discard");
        if (failDiscard || !recording) {
            return false;
        }
        _stopTimer();
        recording = false;
        discarded = true;
        return true;
    }

    function isRecording() as Boolean {
        return recording;
    }

    // Session timer (Activity.Info.timerTime): advances only while started.
    function timerMs() as Number {
        return started ? _timerAccumMs + (_time.nowMs() - _startedAtMs) : _timerAccumMs;
    }

    // Activity.Info.elapsedTime: time since create(), null before any Session.
    function elapsedMs() as Number? {
        var c = _createdAtMs;
        return c == null ? null : _time.nowMs() - c;
    }

    // Number of times `name` appears in the call log.
    function count(name as String) as Number {
        var n = 0;
        for (var i = 0; i < calls.size(); i++) {
            if (calls[i].equals(name)) {
                n++;
            }
        }
        return n;
    }

    private function _deviceLapClose() as Void {
        deviceLaps.add([_takenPeriod, _takenStopSec, _takenPlaySec, _takenSideSec]
            as Array<Number?>);
    }

    private function _stopTimer() as Void {
        if (started) {
            _timerAccumMs += _time.nowMs() - _startedAtMs;
            started = false;
        }
    }
}

// Metrics fake. timerTimeMs/elapsedTimeMs come from the linked FakeRecorder;
// every other field is set directly by the test. nullInfo = true simulates a
// null Activity.Info (all fields null).
(:test)
class FakeMetrics extends MetricsPort {
    var nullInfo as Boolean = false;
    var distanceM as Float? = null;
    var hr as Number? = null;
    var avgHr as Number? = null;
    var maxHr as Number? = null;
    var speedMps as Float? = null;
    var maxSpeedMps as Float? = null;
    var calories as Number? = null;
    var gpsQuality as Number? = null;
    var hrSensorOk as Boolean? = null;
    // Number of read() calls (bounded work per tick, in-match-focus-loss-hardening).
    var readCount as Number = 0;

    private var _rec as FakeRecorder;

    function initialize(rec as FakeRecorder) {
        MetricsPort.initialize();
        _rec = rec;
    }

    function read() as MetricsSnapshot {
        readCount++;
        var s = new MetricsSnapshot();
        if (nullInfo) {
            return s;
        }
        s.timerTimeMs = _rec.timerMs();
        s.elapsedTimeMs = _rec.elapsedMs();
        s.distanceM = distanceM;
        s.hr = hr;
        s.avgHr = avgHr;
        s.maxHr = maxHr;
        s.speedMps = speedMps;
        s.maxSpeedMps = maxSpeedMps;
        s.calories = calories;
        s.gpsQuality = gpsQuality;
        s.hrSensorOk = hrSensorOk;
        return s;
    }
}

// GPS fake: enabled flag plus call counts.
(:test)
class FakeGps extends GpsPort {
    var enabled as Boolean = false;
    var enableCalls as Number = 0;
    var disableCalls as Number = 0;

    function initialize() {
        GpsPort.initialize();
    }

    function enable() as Void {
        enableCalls++;
        enabled = true;
    }

    function disable() as Void {
        disableCalls++;
        enabled = false;
    }
}

// Alert fake: call counts.
(:test)
class FakeAlerts extends AlertPort {
    var endOfHalfCount as Number = 0;
    var goalTickCount as Number = 0;
    var shootoutDecidedCount as Number = 0;
    // Sideline switch cue: sideline(true) to the Sideline, sideline(false)
    // back On pitch (in-match-focus-loss-hardening).
    var sidelineOnCount as Number = 0;
    var sidelineOffCount as Number = 0;

    function initialize() {
        AlertPort.initialize();
    }

    function sideline(on as Boolean) as Void {
        if (on) {
            sidelineOnCount++;
        } else {
            sidelineOffCount++;
        }
    }

    function shootoutDecided() as Void {
        shootoutDecidedCount++;
    }

    function endOfHalf() as Void {
        endOfHalfCount++;
    }

    function goalTick() as Void {
        goalTickCount++;
    }
}

// In-memory KeyValueStore. failWrites = true makes setValue return false
// without storing. Tests may seed `data` directly (e.g. wrong-type values).
(:test)
class MemoryStore extends KeyValueStore {
    var failWrites as Boolean = false;
    var writeCount as Number = 0;
    var data as Dictionary<String, Application.PropertyValueType>;

    function initialize() {
        KeyValueStore.initialize();
        data = {} as Dictionary<String, Application.PropertyValueType>;
    }

    function getValue(k as String) as Application.PropertyValueType? {
        return data.get(k);
    }

    function setValue(k as String, v as Application.PropertyValueType) as Boolean {
        writeCount++;
        if (failWrites) {
            return false;
        }
        data.put(k, v);
        return true;
    }
}
