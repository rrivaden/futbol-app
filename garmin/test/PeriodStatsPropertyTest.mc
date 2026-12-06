// Feature: futbol-activity-tracker, Property 15: Missing data is null, not zero
//
// For any sequence of metric samples in which HR (or speed, or distance) is
// null for every sample taken while the timer ran, the Period's avgHr/maxHr
// (or maxSpeedMps, or distanceM) is null. When playingMs = 0, all physical
// stats are null and playingMs formats as "00:00". When any valid sample
// exists, avgHr equals the rounded mean and maxHr/maxSpeed equal the maximum
// of the valid samples taken while the timer ran.
// Validates: Requirements 3.6, 5.2, 5.5, 5.6
//
// Each iteration drives a PeriodStatsAccumulator through 1..4 Periods (some
// reopened, Req 6.8) with On pitch / Sideline / neither stretches set through
// setPhase() on a FakeTime (in-match-focus-loss-hardening 3.9: Playing Time is
// the pitch stopwatch, distance the on-pitch odometer, sidelineMs the sideline
// stopwatch), and HR, speed and distance missing at random. Per field, an iteration picks "always null",
// "always present" or "random", so all-null stretches are common. A reference
// model of the stopwatches, the odometer and the open Period predicts every
// stat (sidelineMs included); current() (at random steps) and endPeriod() must
// match it exactly, a stat must be null exactly when the
// model has no data (or playingMs == 0), and Format.metric shows "--" exactly
// for null stats. Each iteration builds its own Prng from (base seed +
// iteration), so a failing seed logged here replays with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module PeriodStatsPropertyTests {
    // Fake session state plus the reference model of the stopwatches, the
    // on-pitch odometer and the open Period.
    (:test)
    class PeriodStatsPropState {
        // What the (fake) watch reports. devDist advances at any time.
        var devDist as Float = 0.0;
        var running as Boolean = false;    // On pitch
        var side as Boolean = false;       // on the Sideline (never with running)
        var paused as Boolean = false;     // Period off the pitch throughout: no toggles
        var hrMode as Number = 2;          // 0 always null, 1 always present, 2 random
        var spMode as Number = 2;
        var distMode as Number = 2;
        // Reference stopwatches and odometer (one Match long).
        var pitchMs as Number = 0;
        var sideMs as Number = 0;
        var odoAcc as Float = 0.0;
        var odoFrom as Float? = null;
        // Reference model of the open Period.
        var basePlay as Number = 0;
        var baseSide as Number = 0;
        var baseOdo as Float = 0.0;
        var hrSum as Number = 0;
        var hrCount as Number = 0;
        var maxHr as Number? = null;
        var maxSp as Float? = null;

        function initialize() {
        }

        // Elapsed time: the stopwatch of the current phase advances.
        function elapse(ms as Number) as Void {
            if (running) {
                pitchMs += ms;
            } else if (side) {
                sideMs += ms;
            }
        }

        // Mirrors setPhase(onPitch, sideline, m): an On pitch segment opens at
        // m.distanceM and is added when both of its ends are known.
        function phase(onPitch as Boolean, sideline as Boolean, m as MetricsSnapshot) as Void {
            if (onPitch && !running) {
                odoFrom = m.distanceM;
            } else if (!onPitch && running) {
                var d = m.distanceM;
                var f = odoFrom;
                if (d != null && f != null) {
                    odoAcc += d - f;
                }
                odoFrom = null;
            }
            running = onPitch;
            side = sideline;
        }

        function odo(m as MetricsSnapshot) as Float {
            var d = m.distanceM;
            var f = odoFrom;
            if (running && d != null && f != null) {
                return odoAcc + (d - f);
            }
            return odoAcc;
        }

        function begin(m as MetricsSnapshot) as Void {
            basePlay = pitchMs;
            baseSide = sideMs;
            baseOdo = odo(m);
            hrSum = 0;
            hrCount = 0;
            maxHr = null;
            maxSp = null;
        }

        // Only samples taken On pitch count (Req 5.2).
        function add(m as MetricsSnapshot) as Void {
            if (!running) {
                return;
            }
            var hr = m.hr;
            if (hr != null) {
                hrSum += hr;
                hrCount += 1;
                var mx = maxHr;
                if (mx == null || hr > mx) {
                    maxHr = hr;
                }
            }
            var sp = m.speedMps;
            if (sp != null) {
                var ms = maxSp;
                if (ms == null || sp > ms) {
                    maxSp = sp;
                }
            }
        }
    }

    (:test)
    module PeriodStatsProp {
        const ITERATIONS = 60;     // per test function; two functions => 120
        const SEED_A = 15000;
        const SEED_B = 15500;
        const MAX_STEPS = 20;

        function present(rng as Prng, mode as Number) as Boolean {
            return mode == 1 || (mode == 2 && rng.bool());
        }

        // A snapshot of the current session state with fields missing per mode.
        function snap(rng as Prng, st as PeriodStatsPropState) as MetricsSnapshot {
            var m = new MetricsSnapshot();
            if (present(rng, st.distMode)) {
                m.distanceM = st.devDist;
            }
            if (present(rng, st.hrMode)) {
                m.hr = rng.intIn(40, 210);
            }
            if (present(rng, st.spMode)) {
                // 0.0 is valid data (standing still), distinct from null.
                m.speedMps = rng.intIn(0, 1000).toFloat() / 100.0;
            }
            return m;
        }

        // Match Clock value: 0, negative, below the Period's pitch span (clamps
        // playingMs) or above it.
        function genClock(rng as Prng, st as PeriodStatsPropState) as Number {
            var span = st.pitchMs - st.basePlay;
            if (span < 0) {
                span = 0;
            }
            var k = rng.intIn(0, 5);
            if (k == 0) {
                return 0;
            } else if (k == 1) {
                return rng.intIn(0, span);
            } else if (k == 2) {
                return -rng.intIn(1, 1000);
            }
            return span + rng.intIn(0, 120000);
        }

        function str(v as Numeric?) as String {
            return (v == null) ? "null" : v.toString();
        }

        // got must equal exp, be null exactly when exp is null, and format as "--"
        // exactly when null.
        function cmp(name as String, got as Numeric?, exp as Numeric?, decimals as Number) as String? {
            if ((got == null) != (exp == null) || (got != null && exp != null && (got as Object) != (exp as Object))) {
                return name + " " + str(got) + " != expected " + str(exp);
            }
            var txt = Format.metric(got, decimals);
            if (txt.equals("--") != (got == null)) {
                return name + " " + str(got) + " formats as " + txt;
            }
            return null;
        }

        function check(s as PeriodStats, st as PeriodStatsPropState, m as MetricsSnapshot,
                       clockMs as Number) as String? {
            var clock = clockMs > 0 ? clockMs : 0;
            var played = st.pitchMs - st.basePlay;
            if (played < 0) {
                played = 0;
            }
            if (played > clock) {
                played = clock;
            }
            if (s.playingMs != played) {
                return "playingMs " + s.playingMs + " != expected " + played + " (clock " + clockMs + ")";
            }
            var side = st.sideMs - st.baseSide;
            if (s.sidelineMs != side) {
                return "sidelineMs " + s.sidelineMs + " != expected " + side;
            }
            var eDist = null as Float?;
            var eAvg = null as Number?;
            var eMaxHr = null as Number?;
            var eMaxSp = null as Float?;
            if (played > 0) {
                if (m.distanceM != null) {
                    eDist = st.odo(m) - st.baseOdo;
                }
                var n = st.hrCount;
                if (n > 0) {
                    // Rounded mean, half up.
                    var q = st.hrSum / n;
                    var r = st.hrSum % n;
                    eAvg = (2 * r >= n) ? q + 1 : q;
                }
                eMaxHr = st.maxHr;
                eMaxSp = st.maxSp;
            } else if (!Format.mmss(s.playingMs).equals("00:00")) {
                return "playingMs 0 formats as " + Format.mmss(s.playingMs);
            }
            var err = cmp("distanceM", s.distanceM, eDist, 2);
            if (err == null) {
                err = cmp("avgHr", s.avgHr, eAvg, 0);
            }
            if (err == null) {
                err = cmp("maxHr", s.maxHr, eMaxHr, 0);
            }
            if (err == null) {
                err = cmp("maxSpeedMps", s.maxSpeedMps, eMaxSp, 1);
            }
            return err;
        }

        // Elapses time on the FakeTime and the model; device distance moves
        // more while On pitch but also off it (only On pitch distance counts).
        function elapse(rng as Prng, t as FakeTime, st as PeriodStatsPropState, maxMs as Number) as Void {
            var dt = rng.intIn(0, maxMs);
            t.advance(dt);
            st.elapse(dt);
            st.devDist += rng.intIn(0, st.running ? 900 : 200).toFloat() / 100.0;
        }

        // Sets the phase on the accumulator and the model with one snapshot.
        function setPhase(rng as Prng, a as PeriodStatsAccumulator, st as PeriodStatsPropState,
                          onPitch as Boolean, sideline as Boolean) as Void {
            var m = snap(rng, st);
            a.setPhase(onPitch, sideline, m);
            st.phase(onPitch, sideline, m);
        }

        // n random steps: change phase (On pitch, Sideline or neither), or
        // elapse time and sample; sometimes also check current().
        function steps(rng as Prng, a as PeriodStatsAccumulator, t as FakeTime,
                       st as PeriodStatsPropState, n as Number) as String? {
            for (var k = 0; k < n; k++) {
                var op = rng.intIn(0, 9);
                if (op == 0 && !st.paused) {
                    var on = !st.running;
                    setPhase(rng, a, st, on, !on && rng.bool());
                    continue;
                }
                if (op == 2 && !st.running) {
                    setPhase(rng, a, st, false, !st.side);
                    continue;
                }
                elapse(rng, t, st, 3000);
                var m = snap(rng, st);
                a.sample(m, st.running);
                st.add(m);
                if (op == 1) {
                    var cm = snap(rng, st);
                    var c = genClock(rng, st);
                    var err = check(a.current(cm, c), st, cm, c);
                    if (err != null) {
                        return "step " + k + " current(): " + err;
                    }
                }
            }
            return null;
        }

        function iteration(rng as Prng) as String? {
            var t = new FakeTime(rng.intIn(0, 600000));
            var a = new PeriodStatsAccumulator(t);
            var st = new PeriodStatsPropState();
            st.hrMode = rng.intIn(0, 2);
            st.spMode = rng.intIn(0, 2);
            st.distMode = rng.intIn(0, 2);
            st.devDist = rng.intIn(0, 100000).toFloat() / 10.0;
            var nPeriods = rng.intIn(1, 4);
            for (var p = 1; p <= nPeriods; p++) {
                // A gap before the Period in the previous phase, then its phase.
                elapse(rng, t, st, 5000);
                st.paused = rng.intIn(0, 4) == 0;
                var on = !st.paused && rng.bool();
                setPhase(rng, a, st, on, !on && rng.bool());
                var bm = snap(rng, st);
                a.beginPeriod(p, bm);
                st.begin(bm);
                // 1 in 4 Periods is reopened once (Req 6.8): same record, same model.
                var phases = (rng.intIn(0, 3) == 0) ? 2 : 1;
                for (var ph = 0; ph < phases; ph++) {
                    if (ph == 1) {
                        a.reopen();
                    }
                    var where = "period " + p + " phase " + ph + ", ";
                    var err = steps(rng, a, t, st, rng.intIn(0, MAX_STEPS));
                    if (err != null) {
                        return where + err;
                    }
                    var em = snap(rng, st);
                    var c = genClock(rng, st);
                    var s = a.endPeriod(em, c, rng.intIn(1, 60));
                    err = check(s, st, em, c);
                    if (err != null) {
                        return where + "endPeriod(): " + err;
                    }
                    var recs = a.records();
                    if (recs.size() != p || recs[p - 1] != s) {
                        return where + "records() size " + recs.size() + " != " + p + " or last record differs";
                    }
                }
            }
            return null;
        }

        function run(logger as Test.Logger, baseSeed as Number) as Boolean {
            for (var it = 0; it < ITERATIONS; it++) {
                var seed = baseSeed + it;
                var err = iteration(new Prng(seed));
                if (err != null) {
                    logger.error("Property 15 failed: seed " + seed + ", " + err);
                    return false;
                }
            }
            return true;
        }
    }

    // Seeds 15000..15059.
    (:test)
    function periodStatsPropertyNullNotZeroA(logger as Test.Logger) as Boolean {
        return PeriodStatsProp.run(logger, PeriodStatsProp.SEED_A);
    }

    // Seeds 15500..15559.
    (:test)
    function periodStatsPropertyNullNotZeroB(logger as Test.Logger) as Boolean {
        return PeriodStatsProp.run(logger, PeriodStatsProp.SEED_B);
    }
}
