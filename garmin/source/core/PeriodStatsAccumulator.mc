import Toybox.Lang;

// Per-Period stats accumulator (design: "PeriodStatsAccumulator (core)"). The only
// producer of PeriodStats, and where "Playing Time <= Match Clock" and
// "null, not zero" are enforced (Req 5.2, 5.4, 5.5, 5.6).
//
// Lifecycle per Period: beginPeriod -> sample* -> endPeriod. reopen() after the
// last endPeriod continues the same record (Req 6.8): baselines and HR/speed
// accumulators are kept and the next endPeriod replaces that record.
//
// Playing Time and Sideline time are app-owned (in-match-focus-loss-hardening
// design, section 2): a pitch stopwatch and a sideline stopwatch (two
// MatchClock instances, one Match long) follow the state through setPhase(),
// which the controller calls on every state change. The on-pitch odometer sums
// device distance over On pitch stretches only. Per-Period values are the
// stopwatch / odometer values minus the baselines taken at beginPeriod.
class PeriodStatsAccumulator {
    static const MAX_RECORDS = 4;

    private var _records as Array<PeriodStats>;
    private var _open as Boolean = false;
    private var _reopened as Boolean = false;  // open Period is the last record
    private var _period as Number = 0;
    private var _pitch as MatchClock;          // runs exactly while On pitch (PLAYING)
    private var _side as MatchClock;           // runs exactly while on the Sideline (PAUSED)
    private var _distAcc as Float = 0.0;       // distance over closed On pitch stretches
    private var _distFrom as Float? = null;    // device distance at the last On pitch start
    private var _basePlay as Number = 0;
    private var _baseSide as Number = 0;
    private var _baseDist as Float = 0.0;
    private var _hrSum as Number = 0;
    private var _hrCount as Number = 0;
    private var _maxHr as Number? = null;
    private var _maxSpeedMps as Float? = null;

    function initialize(time as TimeSource) {
        _records = [] as Array<PeriodStats>;
        _pitch = new MatchClock(time);
        _side = new MatchClock(time);
    }

    // Follows the Match state (idempotent): onPitch = PLAYING, sideline =
    // PAUSED. On a rising On pitch edge the pitch stopwatch starts and the
    // odometer segment opens at m.distanceM; on a falling edge the segment is
    // added to the odometer (when both ends are known) and the stopwatch stops.
    function setPhase(onPitch as Boolean, sideline as Boolean, m as MetricsSnapshot) as Void {
        if (onPitch && !_pitch.isRunning()) {
            _pitch.start();
            _distFrom = m.distanceM;
        } else if (!onPitch && _pitch.isRunning()) {
            var d = m.distanceM;
            var f = _distFrom;
            if (d != null && f != null) {
                _distAcc += d - f;
            }
            _distFrom = null;
            _pitch.stop();
        }
        if (sideline) {
            _side.start();
        } else {
            _side.stop();
        }
    }

    // True while the pitch stopwatch runs.
    function onPitch() as Boolean {
        return _pitch.isRunning();
    }

    // Starts Period n and baselines the pitch and sideline stopwatches and the
    // on-pitch odometer. At most MAX_RECORDS records are allocated; further
    // calls are ignored (Req 5.4).
    function beginPeriod(n as Number, m as MetricsSnapshot) as Void {
        if (_records.size() >= MAX_RECORDS) {
            _open = false;
            return;
        }
        _period = n;
        _basePlay = _pitch.valueMs();
        _baseSide = _side.valueMs();
        _baseDist = _pitchDist(m);
        _hrSum = 0;
        _hrCount = 0;
        _maxHr = null;
        _maxSpeedMps = null;
        _open = true;
        _reopened = false;
    }

    // Accumulates HR sum/count, max HR and max speed. Ignored while not On
    // pitch (the caller passes state == PLAYING; Req 5.2), while no Period is
    // open, and per value when HR or speed is null.
    function sample(m as MetricsSnapshot, timerRunning as Boolean) as Void {
        if (!_open || !timerRunning) {
            return;
        }
        var hr = m.hr;
        if (hr != null) {
            _hrSum += hr;
            _hrCount += 1;
            var mx = _maxHr;
            if (mx == null || hr > mx) {
                _maxHr = hr;
            }
        }
        var sp = m.speedMps;
        if (sp != null) {
            var ms = _maxSpeedMps;
            if (ms == null || sp > ms) {
                _maxSpeedMps = sp;
            }
        }
    }

    // Req 6.8: continue the last record. No-op if a Period is open or none exists.
    function reopen() as Void {
        if (!_open && _records.size() > 0) {
            _open = true;
            _reopened = true;
        }
    }

    // Closes the open Period and stores its record (replacing it after reopen()).
    // If no Period is open, returns the last record unchanged (or an empty one).
    function endPeriod(m as MetricsSnapshot, clockMs as Number, halfLenMin as Number) as PeriodStats {
        if (!_open) {
            return lastOrEmpty();
        }
        var s = build(m, clockMs);
        var stop = clockMs - halfLenMin * 60000;
        s.stoppageMs = stop > 0 ? stop : 0;
        if (_reopened) {
            _records[_records.size() - 1] = s;   // same record, no new allocation
        } else {
            _records.add(s);
        }
        _open = false;
        _reopened = false;
        return s;
    }

    // Live stats of the open Period (stoppageMs is 0: Half Length is not known
    // here). If no Period is open, the last closed record (or an empty one).
    function current(m as MetricsSnapshot, clockMs as Number) as PeriodStats {
        if (!_open) {
            return lastOrEmpty();
        }
        return build(m, clockMs);
    }

    // Closed records, oldest first, size <= MAX_RECORDS.
    function records() as Array<PeriodStats> {
        return _records;
    }

    function isOpen() as Boolean {
        return _open;
    }

    private function lastOrEmpty() as PeriodStats {
        var n = _records.size();
        return n > 0 ? _records[n - 1] : new PeriodStats(_period);
    }

    // On-pitch odometer: closed stretches plus the live segment while On
    // pitch (the live part is 0 when either end is unknown).
    private function _pitchDist(m as MetricsSnapshot) as Float {
        var d = m.distanceM;
        var f = _distFrom;
        if (_pitch.isRunning() && d != null && f != null) {
            return _distAcc + (d - f);
        }
        return _distAcc;
    }

    private function build(m as MetricsSnapshot, clockMs as Number) as PeriodStats {
        var s = new PeriodStats(_period);
        var clock = clockMs > 0 ? clockMs : 0;
        s.durationMs = clock;

        // playingMs = clamp(pitch - base, 0, clockMs).
        var played = _pitch.valueMs() - _basePlay;
        if (played < 0) {
            played = 0;
        }
        if (played > clock) {
            played = clock;
        }
        s.playingMs = played;
        var side = _side.valueMs() - _baseSide;
        s.sidelineMs = side > 0 ? side : 0;

        // All physical stats are null when nothing was played (Req 5.6).
        if (played == 0) {
            return s;
        }
        if (m.distanceM != null) {
            s.distanceM = _pitchDist(m) - _baseDist;
        }
        if (_hrCount > 0) {
            // round(hrSum / hrCount) in integer arithmetic (HR values are positive).
            s.avgHr = (2 * _hrSum + _hrCount) / (2 * _hrCount);
        }
        s.maxHr = _maxHr;
        s.maxSpeedMps = _maxSpeedMps;
        return s;
    }
}
