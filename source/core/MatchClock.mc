import Toybox.Lang;
// Match Clock (design: "MatchClock (core)"). App-owned, measured with a TimeSource
// (System.getTimer() on device). Runs from kickoff until the user ends the Period,
// regardless of pauses (Req 2.2, 4.10). start() without reset() continues from the
// frozen value (Req 6.8).
class MatchClock {
    private var _time as TimeSource;
    private var _accumulatedMs as Number = 0;
    private var _startMs as Number = 0;
    private var _running as Boolean = false;

    function initialize(time as TimeSource) {
        _time = time;
    }

    // Value 0, stopped.
    function reset() as Void {
        _accumulatedMs = 0;
        _startMs = 0;
        _running = false;
    }

    // startMs = now. No-op while already running, so a repeated start never
    // drops the time accumulated since the previous start.
    function start() as Void {
        if (!_running) {
            _startMs = _time.nowMs();
            _running = true;
        }
    }

    // accumulatedMs += now - startMs. No-op while stopped.
    function stop() as Void {
        if (_running) {
            _accumulatedMs += _time.nowMs() - _startMs;
            _running = false;
        }
    }

    function isRunning() as Boolean {
        return _running;
    }

    // accumulatedMs + (running ? now - startMs : 0)
    function valueMs() as Number {
        return _running ? _accumulatedMs + (_time.nowMs() - _startMs) : _accumulatedMs;
    }

    // max(0, valueMs - halfLengthMin * 60000) (Req 4.3)
    function stoppageMs(halfLengthMin as Number) as Number {
        var s = valueMs() - halfLengthMin * 60000;
        return s > 0 ? s : 0;
    }
}
