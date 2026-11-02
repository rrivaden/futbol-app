import Toybox.Activity;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Sensor;
// MetricsPort adapter (design: Ports, MetricsSnapshot). Copies Activity.Info values
// as-is (null stays null, never 0); the snapshot types match Activity.Info at API 1.0.0,
// so no conversion is needed. GPS quality comes from Position.getInfo().accuracy and
// HR status from Sensor.getInfo().heartRate. A null Activity.Info gives a snapshot with
// every field null, including gpsQuality and hrSensorOk (design.md, Ports.mc).
class ActivityMetrics extends MetricsPort {
    function initialize() {
        MetricsPort.initialize();
    }
    function read() as MetricsSnapshot {
        var s = new MetricsSnapshot();
        var info = Activity.getActivityInfo() as Activity.Info?;
        if (info == null) {
            return s;
        }
        s.timerTimeMs = info.timerTime;
        s.elapsedTimeMs = info.elapsedTime;
        s.distanceM = info.elapsedDistance;
        s.hr = info.currentHeartRate;
        s.avgHr = info.averageHeartRate;
        s.maxHr = info.maxHeartRate;
        s.speedMps = info.currentSpeed;
        s.maxSpeedMps = info.maxSpeed;
        s.calories = info.calories;
        s.gpsQuality = Position.getInfo().accuracy as Number;
        s.hrSensorOk = Sensor.getInfo().heartRate != null;
        return s;
    }
}
