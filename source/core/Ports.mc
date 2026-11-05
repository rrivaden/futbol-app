import Toybox.Application;
import Toybox.Lang;

// Core ports (design: "Ports (core, Ports.mc)"). Base classes with no-op bodies;
// platform adapters (source/platform) and test fakes (test/Fakes.mc) override them.
// Core code must not import WatchUi or any device-only module. Toybox.Application is
// imported only for the PropertyValueType alias; Application.Storage is never called here.

// Plain nullable activity values. A null Activity.Info gives a snapshot with every field null.
class MetricsSnapshot {
    var timerTimeMs as Number? = null;    // Activity.Info.timerTime (Session timer, ms); diagnostic only
    var elapsedTimeMs as Number? = null;  // Activity.Info.elapsedTime (ms)
    var distanceM as Float? = null;       // Activity.Info.elapsedDistance (m)
    var hr as Number? = null;             // currentHeartRate (bpm)
    var avgHr as Number? = null;          // averageHeartRate (bpm)
    var maxHr as Number? = null;          // maxHeartRate (bpm)
    var speedMps as Float? = null;        // currentSpeed (m/s)
    var maxSpeedMps as Float? = null;     // maxSpeed (m/s)
    var calories as Number? = null;       // calories (kcal)
    var gpsQuality as Number? = null;     // Position.QUALITY_* value
    var hrSensorOk as Boolean? = null;    // HR sensor delivering data

    function initialize() {
    }
}

// Which FIT developer fields RecorderPort.create() must create. The lap fields
// (period, stoppage_time, playing_time, sideline_time) and session fields
// (half_length, num_periods, position, total_playing_time, total_sideline_time)
// are always created; home_score/away_score only when score tracking is on at
// match start (design: FIT Schema, Assumption 9); et_length/pen_home/pen_away only
// when Knockout is on at match start (extra-time-and-penalties, Req 8.2, 8.3).
class FieldSpec {
    var scoreFields as Boolean;
    var knockoutFields as Boolean;

    function initialize(scoreFields as Boolean, knockoutFields as Boolean) {
        self.scoreFields = scoreFields;
        self.knockoutFields = knockoutFields;
    }
}

// Monotonic milliseconds (System.getTimer() on device).
class TimeSource {
    function initialize() {
    }

    function nowMs() as Number {
        return 0;
    }
}

// Activity metrics source (Activity.Info + Sensor/Position on device).
class MetricsPort {
    function initialize() {
    }

    function read() as MetricsSnapshot {
        return new MetricsSnapshot();
    }
}

// ActivityRecording.Session + FitContributor fields.
class RecorderPort {
    function initialize() {
    }

    // createSession + createField for every FitSchema id with
    // FitSchema.inSpec(id, scoreFields, knockoutFields): ids 0 to 4 and the
    // time fields 10 to 13 always, 5 to 6 and 7 to 9 per FieldSpec. The device
    // recorder uses the Training / Cardio Training sport pair (final after D5,
    // fallback soccer 7 / 0 per O1) and retries once when a leftover Session
    // makes field creation fail. False on failure.
    function create(fields as FieldSpec) as Boolean {
        return false;
    }

    function start() as Void {
    }

    function stop() as Void {
    }

    function addLap() as Void {
    }

    function setLapFields(period as Number, stoppageSec as Number) as Void {
    }

    // Keep the open lap's and the session's values current; not a lap boundary.
    // Period and stoppage (lap), Playing Time and Sideline time of the open
    // lap and of the whole Session, all in seconds.
    function refreshLive(period as Number, stoppageSec as Number, lapPlaySec as Number,
                         lapSideSec as Number, totalPlaySec as Number,
                         totalSideSec as Number) as Void {
    }

    function setSessionFields(halfLen as Number, numPeriods as Number, position as Number,
                              home as Number?, away as Number?) as Void {
    }

    // et_length, pen_home, pen_away session fields (Knockout At Kickoff only). A
    // separate method keeps the Knockout-off call log identical to today's.
    function setKnockoutFields(etLen as Number, penHome as Number, penAway as Number) as Void {
    }

    // false on failure
    function save() as Boolean {
        return false;
    }

    // false on failure
    function discard() as Boolean {
        return false;
    }

    function isRecording() as Boolean {
        return false;
    }
}

// Position location events.
class GpsPort {
    function initialize() {
    }

    function enable() as Void {
    }

    function disable() as Void {
    }
}

// Attention vibration/tone alerts.
class AlertPort {
    function initialize() {
    }

    function endOfHalf() as Void {
    }

    function goalTick() as Void {
    }

    // Shootout became decided (Req 6.1).
    function shootoutDecided() as Void {
    }

    // Sideline switch: on = Playing -> Paused, off = Paused -> Playing.
    function sideline(on as Boolean) as Void {
    }
}

// Application.Storage on device.
class KeyValueStore {
    function initialize() {
    }

    function getValue(k as String) as Application.PropertyValueType? {
        return null;
    }

    // false on failure
    function setValue(k as String, v as Application.PropertyValueType) as Boolean {
        return false;
    }
}
