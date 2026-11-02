import Toybox.Lang;
import Toybox.Position;
import Toybox.Test;
(:test)
module ActivityMetricsTests {
    // On the simulator with no activity running, read() must not throw. Any value it
    // returns must keep the snapshot types; gpsQuality, when set, is a Position.QUALITY_*.
    (:test)
    function readWithoutActivityDoesNotThrow(logger as Test.Logger) as Boolean {
        var s = new ActivityMetrics().read();
        var q = s.gpsQuality;
        var okQ = q == null
            || (q >= Position.QUALITY_NOT_AVAILABLE && q <= Position.QUALITY_GOOD);
        logger.debug("gpsQuality=" + q + " hrSensorOk=" + s.hrSensorOk
            + " timerTimeMs=" + s.timerTimeMs);
        return okQ;
    }
}
