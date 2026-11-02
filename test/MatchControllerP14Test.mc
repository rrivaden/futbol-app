// Feature: futbol-activity-tracker, Property 14: Number of Periods never below the current Period
//
// For any Match state with current Period k, minNumPeriods() is k in Playing,
// Paused, Summary and SaveMenu and k+1 in Halftime, and no successful setNumPeriods call leaves
// numPeriods < k.
// Validates: Requirements 8.5
//
// Each iteration wires a MatchController to the fakes and drives it with a
// random sequence of intents (button, Resume/Stop taps, End Half, Summary
// done, Resume/Save/Discard from the Save menu with random save/discard
// failures, Half Length changes, ticks, time advances, app exit) mixed with
// applyNumPeriods(v) for v in 0..5 in every state. An independent reference
// model (written from the design's state diagram and Property 14) tracks the
// state, Period and the Number of Periods. After every step the test checks:
//   - controller state, Period, settings.numPeriods() and minNumPeriods()
//     agree with the model (min = k in Playing/Paused/Summary/SaveMenu, k+1 in
//     Halftime, 1 in PreMatch);
//   - applyNumPeriods(v) is accepted iff max(1, min) <= v <= 4; a rejected
//     value leaves numPeriods unchanged and makes no recorder call; an
//     accepted one during a Session pushes the session fields (exactly one
//     setSessionFields call carrying v), and outside a Session pushes nothing;
//   - numPeriods >= k in Playing/Paused/Summary/SaveMenu (also after Resume
//     from the Save menu) and >= k+1 in Halftime;
//   - a new Period never starts with a number above numPeriods.
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed logged here replays exactly with `new Prng(seed)`. Iterations
// are split by seed range across several (:test) functions to stay under the
// simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP14Tests {
    // Controller wired to fakes (mirrors P3Rig).
    (:test)
    class P14Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        function initialize(startMs as Number) {
            time = new FakeTime(startMs);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }
    }

    // Reference model: state, Period, Number of Periods.
    (:test)
    class P14Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var numPeriods as Number = 2;   // SettingsModel default
        var endedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime

        function initialize() {
        }

        // A Session exists from a successful start until Save, Discard or exit
        // (create never fails in this test).
        function inSession() as Boolean {
            return state != MatchState.PRE_MATCH;
        }

        // Property 14 / Assumption 8.
        function minNumPeriods() as Number {
            if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                return period;
            }
            if (state == MatchState.HALFTIME) {
                return period + 1;
            }
            return 1;
        }

        // Req 8.1, 8.2, 8.5: accepted iff max(1, min) <= v <= 4.
        function accepts(v as Number) as Boolean {
            var lo = minNumPeriods();
            if (lo < 1) {
                lo = 1;
            }
            return v >= lo && v <= 4;
        }

        function setNumPeriods(v as Number) as Void {
            numPeriods = v;
        }

        function reset() as Void {

            endedAtHt = false;
            state = MatchState.PRE_MATCH;
            period = 0;
        }

        // Returns true when a new Period starts.
        function button() as Boolean {
            switch (state) {
                case MatchState.PRE_MATCH:
                    state = MatchState.PLAYING;
                    period = 1;
                    return true;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    state = MatchState.PLAYING;
                    period += 1;
                    return true;
                case MatchState.SUMMARY:
                    state = MatchState.SAVE_MENU;
                    break;
            }
            return false;
        }

        function resumeTap() as Void {
            if (state == MatchState.PAUSED) {
                state = MatchState.PLAYING;
            }
        }

        function stopTap() as Void {
            if (state == MatchState.PAUSED) {
                state = MatchState.SUMMARY;
            }
        }

        // Halftime iff period < numPeriods, else Summary(FINISHED).
        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
            state = period < numPeriods ? MatchState.HALFTIME : MatchState.SUMMARY;
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        // End Match in Halftime (Req 7.8): Summary, nothing else changes.

        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                endedAtHt = true;
            }

        }


        // After End Match, Resume returns to Halftime (Req 6.10); Number of

        // Periods is raised to Period + 1 if it was lowered to Period.

        function resumeChosen() as Void {
            if (state == MatchState.SAVE_MENU && endedAtHt) {
                state = MatchState.HALFTIME;
                endedAtHt = false;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
            } else if (state == MatchState.SAVE_MENU) {
                state = MatchState.PLAYING;
            }
        }

        function finish(success as Boolean) as Void {
            if (state == MatchState.SAVE_MENU && success) {
                reset();
            }
        }

        function appExit() as Void {
            if (state != MatchState.PRE_MATCH) {
                reset();
            }
        }
    }

    (:test)
    module P14Prop {
        const ITERATIONS_PER_TEST = 25;
        const STEPS = 60;
        const SEED = 140000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 14 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Controller vs model and the Property 14 invariants; null when they hold.
        function compare(r as P14Rig, m as P14Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if (c.getPeriod() != m.period) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            var np = r.settings.numPeriods();
            if (np != m.numPeriods) {
                return "numPeriods " + np + " != model " + m.numPeriods;
            }
            if (c.minNumPeriods() != m.minNumPeriods()) {
                return "minNumPeriods " + c.minNumPeriods() + " != model " + m.minNumPeriods()
                    + " (state " + m.state + ", period " + m.period + ")";
            }
            if (m.inSession() && m.state != MatchState.HALFTIME && np < m.period) {
                return "numPeriods " + np + " < current Period " + m.period;
            }
            if (m.state == MatchState.HALFTIME && np < m.period + 1) {
                return "numPeriods " + np + " < " + (m.period + 1) + " in Halftime";
            }
            return null;
        }

        // applyNumPeriods(v) with its own checks.
        function applyNp(rng as Prng, r as P14Rig, m as P14Model) as String {
            var c = r.ctl;
            var v = rng.intIn(0, 5);
            var expect = m.accepts(v);
            var before = r.settings.numPeriods();
            var nCalls = r.rec.calls.size();
            var lastField = r.rec.numPeriods;
            var ok = c.applyNumPeriods(v);
            var op = "applyNumPeriods " + v + " (state " + m.state + ", period " + m.period + ")";
            if (ok != expect) {
                return "!" + op + " returned " + ok + ", expected " + expect;
            }
            if (!ok) {
                if (r.settings.numPeriods() != before) {
                    return "!" + op + " rejected but numPeriods " + before + " -> " + r.settings.numPeriods();
                }
                if (r.rec.calls.size() != nCalls || r.rec.numPeriods != lastField) {
                    return "!" + op + " rejected but recorder was called";
                }
                return op + " rejected";
            }
            m.setNumPeriods(v);
            if (m.inSession()) {
                if (r.rec.calls.size() != nCalls + 1
                        || !r.rec.calls[nCalls].equals("setSessionFields")) {
                    return "!" + op + " accepted in Session without exactly one setSessionFields";
                }
                if (r.rec.numPeriods != v) {
                    return "!" + op + " session field num_periods " + r.rec.numPeriods;
                }
            } else if (r.rec.calls.size() != nCalls) {
                return "!" + op + " accepted outside a Session but recorder was called";
            }
            return op;
        }

        // One step. Returns the op description, or an error prefixed with "!".
        function step(rng as Prng, r as P14Rig, m as P14Model) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 41);
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 12) {
                return applyNp(rng, r, m);
            } else if (k < 19) {
                c.onButton();
                if (m.button() && m.period > m.numPeriods) {
                    return "!button started Period " + m.period + " above numPeriods " + m.numPeriods;
                }
                if (c.getPeriod() > r.settings.numPeriods()) {
                    return "!button: Period " + c.getPeriod() + " above numPeriods " + r.settings.numPeriods();
                }
                return "button";
            } else if (k < 21) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 23) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 27) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 29) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 32) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 33) {
                var sFail = rng.intIn(0, 2) == 0;
                r.rec.failSave = sFail;
                var sInMenu = m.state == MatchState.SAVE_MENU;
                var sOk = c.onSaveChosen();
                r.rec.failSave = false;
                m.finish(!sFail);
                if (sOk != (sInMenu && !sFail)) {
                    return "!save returned " + sOk + " (fail " + sFail + ")";
                }
                return "save fail=" + sFail;
            } else if (k < 34) {
                var dFail = rng.intIn(0, 2) == 0;
                r.rec.failDiscard = dFail;
                var dInMenu = m.state == MatchState.SAVE_MENU;
                var dOk = c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                m.finish(!dFail);
                if (dOk != (dInMenu && !dFail)) {
                    return "!discard returned " + dOk + " (fail " + dFail + ")";
                }
                return "discard fail=" + dFail;
            } else if (k < 35) {
                var len = rng.intIn(1, 60);
                c.applyHalfLength(len);
                return "halfLength " + len;
            } else if (k < 37) {
                c.tick();
                return "tick";
            } else if (k == 37 && rng.intIn(0, 3) == 0) {
                c.onAppExit();
                m.appExit();
                return "appExit";
            }
            var ms = rng.intIn(0, 10 * 60000);
            r.time.advance(ms);
            return "advance " + ms;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P14Rig(rng.intIn(0, 1000000));
                var m = new P14Model();
                for (var s = 1; s <= STEPS; s++) {
                    var op = step(rng, r, m);
                    if (op.find("!") == 0) {
                        return fail(logger, seed, s, op.substring(1, op.length()) as String, "step check");
                    }
                    var err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op, err);
                    }
                }
            }
            return true;
        }
    }

    (:test)
    function matchControllerP14NumPeriodsMinimumSeeds0(logger as Test.Logger) as Boolean {
        return P14Prop.run(logger, 0, P14Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP14NumPeriodsMinimumSeeds1(logger as Test.Logger) as Boolean {
        return P14Prop.run(logger, P14Prop.ITERATIONS_PER_TEST, P14Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP14NumPeriodsMinimumSeeds2(logger as Test.Logger) as Boolean {
        return P14Prop.run(logger, 2 * P14Prop.ITERATIONS_PER_TEST, P14Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP14NumPeriodsMinimumSeeds3(logger as Test.Logger) as Boolean {
        return P14Prop.run(logger, 3 * P14Prop.ITERATIONS_PER_TEST, P14Prop.ITERATIONS_PER_TEST);
    }
}
