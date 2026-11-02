import Toybox.Lang;

// Per-Period stats accumulator (design: "PeriodStatsAccumulator (core)"). The only
// producer of PeriodStats, and where "Playing Time <= Match Clock" and
// "null, not zero" are enforced (Req 5.2, 5.4, 5.5, 5.6).
//
// Lifecycle per Period: beginPeriod -> sample* -> endPeriod. reopen() after the
// last endPeriod continues the same record (Req 6.8): baselines and HR/speed
// accumulators are kept and the next endPeriod replaces that record.
class PeriodStatsAccumulator {
    static const MAX_RECORDS = 4;

    private var _records as Array<PeriodStats>;
    private var _open as Boolean = false;
    private var _reopened as Boolean = false;  // open Period is the last record
    private var _period as Number = 0;
    private var _baseTimerMs as Number = 0;
    private var _baseDistanceM as Float? = null;
    private var _hrSum as Number = 0;
    private var _hrCount as Number = 0;
    private var _maxHr as Number? = null;
    private var _maxSpeedMps as Float? = null;

    function initialize() {
        _records = [] as Array<PeriodStats>;
    }

    // Starts Period n and snapshots the timerTime and distance baselines.
    // At most MAX_RECORDS records are allocated; further calls are ignored (Req 5.4).
    // A null timerTime baseline counts as 0 (the Session timer has not run yet).
    function beginPeriod(n as Number, m as MetricsSnapshot) as Void {
        if (_records.size() >= MAX_RECORDS) {
            _open = false;
            return;
        }
        _period = n;
        var t = m.timerTimeMs;
        _baseTimerMs = (t != null) ? t : 0;
        _baseDistanceM = m.distanceM;
        _hrSum = 0;
        _hrCount = 0;
        _maxHr = null;
        _maxSpeedMps = null;
        _open = true;
        _reopened = false;
    }

    // Accumulates HR sum/count, max HR and max speed. Ignored while the Session
    // timer is not running (Req 5.2), while no Period is open, and per value when
    // HR or speed is null.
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

    private function build(m as MetricsSnapshot, clockMs as Number) as PeriodStats {
        var s = new PeriodStats(_period);
        var clock = clockMs > 0 ? clockMs : 0;
        s.durationMs = clock;

        // playingMs = min(clockMs, timerTime - base); null timerTime = no progress.
        var t = m.timerTimeMs;
        var played = (t != null) ? t - _baseTimerMs : 0;
        if (played < 0) {
            played = 0;
        }
        if (played > clock) {
            played = clock;
        }
        s.playingMs = played;

        // All physical stats are null when nothing was played (Req 5.6).
        if (played == 0) {
            return s;
        }
        var d = m.distanceM;
        var bd = _baseDistanceM;
        if (d != null && bd != null) {
            s.distanceM = d - bd;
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
