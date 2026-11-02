import Toybox.Lang;
import Toybox.System;

// TimeSource adapter (design: Ports, "TimeSource -> SystemTime").
// System.getTimer() (API 1.0.0) is a monotonic ms counter that wraps after ~25 days.
class SystemTime extends TimeSource {
    function initialize() {
        TimeSource.initialize();
    }

    function nowMs() as Number {
        return System.getTimer();
    }
}
