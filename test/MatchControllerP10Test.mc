// Feature: futbol-activity-tracker, Property 10: GPS enablement by state
//
// For any sequence, the fake GPS is enabled in Playing and Paused, disabled in
// Halftime and after Save, Discard or onAppExit.
// Validates: Requirements 6.5, 6.6, 10.6
//
// Each iteration wires a MatchController to the fakes and drives it with a
// random sequence of intents (all intents, including disallowed ones), lock,
// goals/undo, settings changes, ticks, time advances, rare app exits and
// random create/save/discard failures. An independent reference model,
// written from the design's Property 10 and state diagram, tracks the state,
// Period, lock and the expected GPS flag. After every step FakeGps.enabled
// must equal the model's flag, and it must be on in Playing/Paused and off in
// Halftime and right after a successful Save, Discard or onAppExit.
//
// PreMatch: Property 10 does not constrain it. The design (GPS enablement
// decision) has FutbolApp, not the controller, enable GPS in PreMatch for the
// status display, so the controller must leave GPS as it is in PreMatch,
// including when create() fails ("GPS stays as it was", Error Handling). The
// test simulates the app's PreMatch enable with a direct gps.enable() op and
// expects the controller not to touch the flag until kickoff.
// Summary/SaveMenu (STOPPED and FINISHED): the Session is still in a Period
// or awaiting Save/Discard; the state diagram has no GPS action there, so GPS
// stays on until Save/Discard succeeds or the app exits, and stays on after
// Resume.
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
module MatchControllerP10Tests {
    // Controller wired to fakes (mirrors P3Rig).
    (:test)
    class P10Rig {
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

    // Reference model: state, Period, lock and the expected GPS flag.
    (:test)
    class P10Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var endedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime
        var locked as Boolean = false;
        var gps as Boolean = false;

        function initialize() {
        }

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

        function reset() as Void {

            endedAtHt = false;
            state = MatchState.PRE_MATCH;
            period = 0;
            locked = false;
        }

        // Kickoff (Period 1) or next Period: GPS on.
        function kickoff(p as Number) as Void {
            state = MatchState.PLAYING;
            period = p;
            locked = false;
            gps = true;
        }

        // createOk only matters in PreMatch; a failed create changes nothing.
        function button(createOk as Boolean) as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    if (createOk) {
                        kickoff(1);
                    }
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    state = MatchState.PLAYING;
                    period += 1;
                    gps = true;
                    break;
                case MatchState.SUMMARY:
                    state = MatchState.SAVE_MENU;
                    break;
            }
        }

        function resumeTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.PLAYING;
            }
        }

        function stopTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.SUMMARY;
                locked = false;
            }
        }

        // Not last: Halftime, GPS off. Last: Summary(FINISHED), GPS unchanged.
        function endHalf() as Void {
            if (state != MatchState.PLAYING && state != MatchState.PAUSED) {
                return;
            }
            if (period < numPeriods) {
                state = MatchState.HALFTIME;
                gps = false;
            } else {
                state = MatchState.SUMMARY;
                locked = false;
            }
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
                locked = false;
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

        // Save / Discard: success -> GPS off, PreMatch; failure -> nothing.
        function finish(success as Boolean) as Void {
            if (state == MatchState.SAVE_MENU && success) {
                gps = false;
                reset();
            }
        }

        function setLocked(on as Boolean) as Void {
            if (!on) {
                locked = false;
            } else if (state == MatchState.PLAYING || state == MatchState.PAUSED
                    || state == MatchState.HALFTIME) {
                locked = true;
            }
        }

        // onAppExit: GPS off in every state.
        function appExit() as Void {
            if (state != MatchState.PRE_MATCH) {
                reset();
            }
            gps = false;
        }
    }

    (:test)
    module P10Prop {
        const ITERATIONS_PER_TEST = 30;
        const STEPS = 60;
        const SEED = 100000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 10 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Controller vs model after a step; null when they agree.
        function compare(r as P10Rig, m as P10Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if (c.getPeriod() != m.period) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            if (c.isLocked() != m.locked) {
                return "locked " + c.isLocked() + " != model " + m.locked;
            }
            var on = r.gps.enabled;
            if ((m.state == MatchState.PLAYING || m.state == MatchState.PAUSED) && !on) {
                return "GPS off in state " + m.state;
            }
            if (m.state == MatchState.HALFTIME && on) {
                return "GPS on in Halftime";
            }
            if (on != m.gps) {
                return "GPS " + on + " != model " + m.gps + " (state " + m.state + ")";
            }
            return null;
        }

        // One step: picks and applies an op to the controller and the model.
        // Returns the op description, or an error prefixed with "!" when a step's
        // own expectation fails.
        function step(rng as Prng, r as P10Rig, m as P10Model) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 43);
            if (k >= 42) {
                var fromHalftime = m.state == MatchState.HALFTIME;
                c.onEndMatchConfirmed();
                m.endMatch();
                if (fromHalftime && r.gps.enabled) {
                    return "!GPS on after End Match";
                }
                return "endMatch";
            } else if (k < 7) {
                var cFail = m.state == MatchState.PRE_MATCH && rng.intIn(0, 3) == 0;
                r.rec.failCreate = cFail;
                c.onButton();
                r.rec.failCreate = false;
                m.button(!cFail);
                return "button createFail=" + cFail;
            } else if (k < 9) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 11) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 13) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 15) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 18) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 20) {
                var sFail = rng.intIn(0, 2) == 0;
                r.rec.failSave = sFail;
                var sInMenu = m.state == MatchState.SAVE_MENU;
                var sOk = c.onSaveChosen();
                r.rec.failSave = false;
                m.finish(!sFail);
                if (sOk != (sInMenu && !sFail)) {
                    return "!save returned " + sOk + " (fail " + sFail + ")";
                }
                if (sOk && r.gps.enabled) {
                    return "!GPS on after successful save";
                }
                return "save fail=" + sFail;
            } else if (k < 22) {
                var dFail = rng.intIn(0, 2) == 0;
                r.rec.failDiscard = dFail;
                var dInMenu = m.state == MatchState.SAVE_MENU;
                var dOk = c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                m.finish(!dFail);
                if (dOk != (dInMenu && !dFail)) {
                    return "!discard returned " + dOk + " (fail " + dFail + ")";
                }
                if (dOk && r.gps.enabled) {
                    return "!GPS on after successful discard";
                }
                return "discard fail=" + dFail;
            } else if (k < 24) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked " + on;
            } else if (k < 25) {
                c.onGoal(rng.bool());
                return "goal";
            } else if (k < 26) {
                c.onUndoGoal();
                return "undo";
            } else if (k < 27) {
                var min = m.minNumPeriods();
                var v = rng.intIn(min, 4);
                if (!c.applyNumPeriods(v)) {
                    return "!applyNumPeriods " + v + " rejected (min " + min + ")";
                }
                m.numPeriods = v;
                return "numPeriods " + v;
            } else if (k < 28) {
                var len = rng.intIn(1, 60);
                c.applyHalfLength(len);
                return "halfLength " + len;
            } else if (k < 29) {
                var pos = rng.intIn(0, 4);
                c.applyPosition(pos);
                return "position " + pos;
            } else if (k < 30) {
                var sc = rng.bool();
                c.applyScoreEnabled(sc);
                return "scoreEnabled " + sc;
            } else if (k < 33) {
                c.tick();
                return "tick";
            } else if (k < 34 && m.state == MatchState.PRE_MATCH) {
                // FutbolApp enables GPS in PreMatch for the status display.
                r.gps.enable();
                m.gps = true;
                return "app PreMatch gps.enable";
            } else if (k == 34 && rng.intIn(0, 3) == 0) {
                c.onAppExit();
                m.appExit();
                if (r.gps.enabled) {
                    return "!GPS on after onAppExit";
                }
                return "appExit";
            }
            var ms = rng.intIn(0, 600000);
            r.time.advance(ms);
            return "advance " + ms;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P10Rig(rng.intIn(0, 1000000));
                var m = new P10Model();
                var np = rng.intIn(1, 4);
                if (!r.ctl.applyNumPeriods(np)) {
                    return fail(logger, seed, 0, "numPeriods " + np, "rejected in PreMatch");
                }
                m.numPeriods = np;
                r.ctl.applyHalfLength(rng.intIn(1, 60));
                var err0 = compare(r, m);
                if (err0 != null) {
                    return fail(logger, seed, 0, "initial", err0);
                }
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
    function matchControllerP10GpsEnablementSeeds0(logger as Test.Logger) as Boolean {
        return P10Prop.run(logger, 0, P10Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP10GpsEnablementSeeds1(logger as Test.Logger) as Boolean {
        return P10Prop.run(logger, P10Prop.ITERATIONS_PER_TEST, P10Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP10GpsEnablementSeeds2(logger as Test.Logger) as Boolean {
        return P10Prop.run(logger, 2 * P10Prop.ITERATIONS_PER_TEST, P10Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP10GpsEnablementSeeds3(logger as Test.Logger) as Boolean {
        return P10Prop.run(logger, 3 * P10Prop.ITERATIONS_PER_TEST, P10Prop.ITERATIONS_PER_TEST);
    }
}
