// Feature: futbol-activity-tracker, Property 7: Exactly one lap per Period played
//
// For any sequence ending in Save, or in an app exit during Halftime, addLap()
// is called p - 1 times, where p is the last Period reached, and the saved FIT
// File has exactly p laps, Periods 1..p in order. Each addLap is preceded by
// setLapFields(k, s) with k the Period being closed. A Resume after End Half in
// the last Period adds no lap. End Match in Halftime after Period k (Req 7.8)
// saves exactly k laps; a Resume after it (back to Halftime) adds no lap.
// Validates: Requirements 5.1, 5.3, 6.8, 6.10, 7.8, 9.3
//
// Each iteration plays one random Match on a MatchController wired to the
// fakes: Number of Periods 1-4 (changed mid-match within minNumPeriods()),
// Half Length changes, pauses, lock, Stop / Resume, End Half, Resume after the
// last End Half, failing Save / Discard attempts, ticks and fake time advances.
// The Match is then played out (or stopped) and saved, with 0-2 failing Save
// attempts before the successful one; in about a quarter of the iterations the
// app instead exits (onAppExit) at the first Halftime of the final phase, and
// in about a quarter of the others it ends the Match there with End Match
// (then Summary, Save Menu, Save). End Match (and a Resume back to Halftime)
// is also generated during the random phase. An
// independent reference model, written from the design's state diagram and
// "Lap marking" decision, tracks the state, Period, Number of Periods, Half
// Length and Match Clock, and records the lap expected when it is closed: at
// the kickoff after a non-last Period's Halftime (Period k, frozen clock), at
// Save and at an exit in Halftime:
// [Period, FitSchema.stoppageSec(max(0, clock - Half Length))].
// After the successful Save (or exit), FakeRecorder.closedLaps must equal the expected
// laps: one per Period played, Periods 1..p in order, with the right Stoppage
// Time; addLap() must have been called p - 1 times, each with a setLapFields
// call since the previous lap was closed.
//
// onAppExit is generated only in Halftime (the property's scope); exits from
// other states are covered by the MatchController example tests.
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing
// seed logged here replays exactly. Iterations are split by seed range across
// several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP7Tests {
    // Controller wired to fakes (mirrors P3Rig).
    (:test)
    class P7Rig {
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

    // Reference model: state machine plus the laps expected in the FIT File.
    (:test)
    class P7Model {
        var state as MatchState.Id = MatchState.PRE_MATCH;
        var reason as MatchState.EndReason? = null;
        var period as Number = 0;
        var numPeriods as Number = 2;
        var halfLen as Number = 45;
        var locked as Boolean = false;
        var clockMs as Number = 0;
        var running as Boolean = false;
        // Expected closed laps, [period, stoppageSec], oldest first.
        var laps as Array<Array<Number>>;
        var saved as Boolean = false;

        function initialize() {
            laps = [] as Array<Array<Number>>;
        }

        function inPeriod() as Boolean {
            return state == MatchState.PLAYING || state == MatchState.PAUSED;
        }

        function minNumPeriods() as Number {
            if (inPeriod() || state == MatchState.SUMMARY || state == MatchState.SAVE_MENU) {
                return period;
            }
            if (state == MatchState.HALFTIME) {
                return period + 1;
            }
            return 1;
        }

        // The lap being closed now: current Period and its Stoppage Time.
        function lapNow() as Array<Number> {
            var s = clockMs - halfLen * 60000;
            return [period, s > 0 ? s / 1000 : 0] as Array<Number>;
        }

        function kickoff(p as Number) as Void {
            state = MatchState.PLAYING;
            reason = null;
            period = p;
            clockMs = 0;
            running = true;
        }

        function button() as Void {
            switch (state) {
                case MatchState.PRE_MATCH:
                    locked = false;
                    kickoff(1);
                    break;
                case MatchState.PLAYING:
                    state = MatchState.PAUSED;
                    break;
                case MatchState.PAUSED:
                    state = MatchState.PLAYING;
                    break;
                case MatchState.HALFTIME:
                    // Period k's lap is closed now, from its frozen clock,
                    // before the next Period starts.
                    laps.add(lapNow());
                    kickoff(period + 1);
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

        // Stop does not end the Period and closes no lap.
        function stopTap() as Void {
            if (state == MatchState.PAUSED && !locked) {
                state = MatchState.SUMMARY;
                reason = MatchState.STOPPED;
                locked = false;
            }
        }

        // No lap boundary at End Half. Non-last Period: Halftime; its lap is
        // closed at the next kickoff (or by the save on an exit in Halftime).
        // Last Period: Save closes the final lap.
        function endHalf() as Void {
            if (!inPeriod()) {
                return;
            }
            running = false;
            if (period < numPeriods) {
                state = MatchState.HALFTIME;
            } else {
                state = MatchState.SUMMARY;
                reason = MatchState.FINISHED;
                locked = false;
            }
        }

        function summaryDone() as Void {
            if (state == MatchState.SUMMARY) {
                state = MatchState.SAVE_MENU;
            }
        }

        // End Match in Halftime: no lap boundary; Save closes Period k's lap
        // from its frozen clock, so exactly k laps (Req 7.8).
        function endMatch() as Void {
            if (state == MatchState.HALFTIME) {
                state = MatchState.SUMMARY;
                reason = MatchState.ENDED_AT_HALFTIME;
                locked = false;
            }
        }
        // Resume (after Stop or the last End Half) adds no lap. After End Match
        // it returns to Halftime, clock still frozen, and adds no lap.
        function resumeChosen() as Void {
            if (state == MatchState.SAVE_MENU && reason == MatchState.ENDED_AT_HALFTIME) {
                state = MatchState.HALFTIME;
                reason = null;
                if (numPeriods <= period) {
                    numPeriods = period + 1;
                }
            } else if (state == MatchState.SAVE_MENU) {
                state = MatchState.PLAYING;
                reason = null;
                running = true;
            }
        }

        // Successful Save closes the final lap.
        function save(success as Boolean) as Void {
            if (state == MatchState.SAVE_MENU && success) {
                laps.add(lapNow());
                saved = true;
                state = MatchState.PRE_MATCH;
            }
        }

        // App exit in Halftime: the save closes Period k's lap.
        function appExitInHalftime() as Void {
            if (state == MatchState.HALFTIME) {
                laps.add(lapNow());
                saved = true;
                locked = false;
                state = MatchState.PRE_MATCH;
            }
        }
        function setLocked(on as Boolean) as Void {
            if (!on) {
                locked = false;
            } else if (inPeriod() || state == MatchState.HALFTIME) {
                locked = true;
            }
        }

        function advance(ms as Number) as Void {
            if (running) {
                clockMs += ms;
            }
        }
    }

    (:test)
    module P7Prop {
        const ITERATIONS_PER_TEST = 30;
        const STEPS = 50;
        const SEED = 77000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 7 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Time advance: short, up to 5 min, or up to 30 min (Half Lengths are
        // short, so Stoppage Time is often non-zero).
        function genAdvance(rng as Prng) as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 1500);
            } else if (kind == 3) {
                return rng.intIn(0, 30 * 60000);
            }
            return rng.intIn(0, 5 * 60000);
        }

        // Controller vs model after a step; null when they agree.
        function compare(r as P7Rig, m as P7Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state) {
                return "state " + c.getState() + " != model " + m.state;
            }
            if (c.getPeriod() != (m.saved ? 0 : m.period)) {
                return "period " + c.getPeriod() + " != model " + m.period;
            }
            if (c.isLocked() != m.locked) {
                return "locked " + c.isLocked() + " != model " + m.locked;
            }
            if (!m.saved && c.clockMs() != m.clockMs) {
                return "clockMs " + c.clockMs() + " != model " + m.clockMs;
            }
            if (c.minNumPeriods() != m.minNumPeriods()) {
                return "minNumPeriods " + c.minNumPeriods() + " != model " + m.minNumPeriods();
            }
            if (r.rec.closedLaps.size() != m.laps.size()) {
                return "closedLaps " + r.rec.closedLaps.size() + " != model " + m.laps.size();
            }
            return null;
        }

        // Save attempt from the controller and the model. Returns an error
        // prefixed with "!" or the op description.
        function trySave(r as P7Rig, m as P7Model, failIt as Boolean) as String {
            r.rec.failSave = failIt;
            var inMenu = m.state == MatchState.SAVE_MENU;
            var ok = r.ctl.onSaveChosen();
            r.rec.failSave = false;
            m.save(!failIt);
            if (ok != (inMenu && !failIt)) {
                return "!save returned " + ok + " (fail " + failIt + ", menu " + inMenu + ")";
            }
            return "save fail=" + failIt;
        }

        function setNumPeriods(rng as Prng, r as P7Rig, m as P7Model) as String {
            var min = m.minNumPeriods();
            if (min > 4) {
                return "numPeriods skipped";
            }
            var v = rng.intIn(min, 4);
            if (!r.ctl.applyNumPeriods(v)) {
                return "!applyNumPeriods " + v + " rejected (min " + min + ")";
            }
            m.numPeriods = v;
            return "numPeriods " + v;
        }

        // One random step during the Match. Save and Discard always fail here, so
        // the Match ends only in the final phase.
        function step(rng as Prng, r as P7Rig, m as P7Model) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 41);
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 6) {
                c.onButton();
                m.button();
                return "button";
            } else if (k < 8) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 10) {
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
            } else if (k < 19) {
                return trySave(r, m, true);
            } else if (k < 20) {
                r.rec.failDiscard = true;
                var dOk = c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                if (dOk) {
                    return "!discard returned true with failDiscard";
                }
                return "discard fail";
            } else if (k < 22) {
                var on = rng.bool();
                c.setLocked(on);
                m.setLocked(on);
                return "setLocked " + on;
            } else if (k < 23) {
                c.onGoal(rng.bool());
                return "goal";
            } else if (k < 25) {
                return setNumPeriods(rng, r, m);
            } else if (k < 26) {
                var len = rng.intIn(1, 10);
                if (!c.applyHalfLength(len)) {
                    return "!applyHalfLength " + len + " rejected";
                }
                m.halfLen = len;
                return "halfLength " + len;
            } else if (k < 28) {
                c.tick();
                return "tick";
            }
            var ms = genAdvance(rng);
            r.time.advance(ms);
            m.advance(ms);
            return "advance " + ms;
        }

        // One step of the final phase: drives the Match to a successful Save,
        // either playing out the remaining Periods or stopping.
        function finishStep(rng as Prng, r as P7Rig, m as P7Model, stopEarly as Boolean,
                            saveFails as Number, exitInHalftime as Boolean, endInHalftime as Boolean) as String {
            var c = r.ctl;
            if (m.locked) {
                c.setLocked(false);
                m.setLocked(false);
                return "setLocked false";
            }
            if (rng.intIn(0, 2) == 0) {
                var ms = genAdvance(rng);
                r.time.advance(ms);
                m.advance(ms);
                return "advance " + ms;
            }
            switch (m.state) {
                case MatchState.PLAYING:
                    if (stopEarly) {
                        c.onButton();
                        m.button();
                        return "button";
                    }
                    c.onEndHalfConfirmed();
                    m.endHalf();
                    return "endHalf";
                case MatchState.PAUSED:
                    if (stopEarly) {
                        c.onStopTapped();
                        m.stopTap();
                        return "stopTap";
                    }
                    c.onEndHalfConfirmed();
                    m.endHalf();
                    return "endHalf";
                case MatchState.HALFTIME:
                    if (exitInHalftime) {
                        c.onAppExit();
                        m.appExitInHalftime();
                        return "appExit";
                    }
                    if (endInHalftime) {
                        c.onEndMatchConfirmed();
                        m.endMatch();
                        return "endMatch";
                    }
                    c.onButton();
                    m.button();
                    return "button";
                case MatchState.SUMMARY:
                    c.onSummaryDone();
                    m.summaryDone();
                    return "summaryDone";
                case MatchState.SAVE_MENU:
                    // A STOPPED Match is resumed when it should be played out.
                    if (!stopEarly && m.reason == MatchState.STOPPED) {
                        c.onResumeChosen();
                        m.resumeChosen();
                        return "resumeChosen";
                    }
                    return trySave(r, m, saveFails > 0);
            }
            return "!unexpected state " + m.state;
        }

        // Checks the laps after the successful Save or exit.
        function checkLaps(r as P7Rig, m as P7Model) as String? {
            var closed = r.rec.closedLaps;
            var p = m.period;
            if (m.laps.size() != p) {
                return "model laps " + m.laps.size() + " != Periods played " + p;
            }
            if (closed.size() != p) {
                return "closedLaps " + closed.size() + " != Periods played " + p;
            }
            if (r.rec.count("addLap") != p - 1) {
                return "addLap count " + r.rec.count("addLap") + " != " + (p - 1);
            }
            for (var i = 0; i < p; i++) {
                var got = closed[i];
                var want = m.laps[i];
                if (got[0] != i + 1 || got[0] != want[0] || got[1] != want[1]) {
                    return "lap " + i + " is " + got + ", expected " + want;
                }
            }
            // Each addLap has a setLapFields since the previous lap was closed.
            var calls = r.rec.calls;
            var fieldsSet = false;
            for (var j = 0; j < calls.size(); j++) {
                var name = calls[j];
                if (name.equals("setLapFields")) {
                    fieldsSet = true;
                } else if (name.equals("addLap")) {
                    if (!fieldsSet) {
                        return "addLap at call " + j + " without setLapFields";
                    }
                    fieldsSet = false;
                }
            }
            return null;
        }

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            var endedAtHt = 0;   // iterations saved after End Match in Halftime
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new P7Rig(rng.intIn(0, 1000000));
                var m = new P7Model();
                var np = rng.intIn(1, 4);
                if (!r.ctl.applyNumPeriods(np)) {
                    return fail(logger, seed, 0, "numPeriods " + np, "rejected in PreMatch");
                }
                m.numPeriods = np;
                var hl = rng.intIn(1, 10);
                r.ctl.applyHalfLength(hl);
                m.halfLen = hl;
                r.ctl.onButton();
                m.button();
                var err = compare(r, m);
                if (err != null) {
                    return fail(logger, seed, 0, "start", err);
                }
                var s = 1;
                var steps = rng.intIn(0, STEPS);
                while (s <= steps) {
                    var op = step(rng, r, m);
                    if (op.find("!") == 0) {
                        return fail(logger, seed, s, op.substring(1, op.length()) as String, "step check");
                    }
                    err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op, err);
                    }
                    s++;
                }
                var stopEarly = rng.intIn(0, 3) == 0;
                var saveFails = rng.intIn(0, 2);
                var exitInHalftime = rng.intIn(0, 3) == 0;
                var endInHalftime = !exitInHalftime && rng.intIn(0, 3) == 0;
                var limit = s + 200;
                while (!m.saved) {
                    if (s > limit) {
                        return fail(logger, seed, s, "finish", "Match not saved after 200 final steps");
                    }
                    var op2 = finishStep(rng, r, m, stopEarly, saveFails, exitInHalftime, endInHalftime);
                    if (op2.equals("save fail=true")) {
                        saveFails--;
                    }
                    if (op2.find("!") == 0) {
                        return fail(logger, seed, s, op2.substring(1, op2.length()) as String, "step check");
                    }
                    err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op2, err);
                    }
                    s++;
                }
                err = checkLaps(r, m);
                if (err != null) {
                    return fail(logger, seed, s, "after save", err);
                }
                if (m.reason == MatchState.ENDED_AT_HALFTIME) {
                    endedAtHt++;
                }
            }
            logger.debug("P7 iterations saved after End Match in Halftime: " + endedAtHt + " of " + count);
            return true;
        }
    }

    (:test)
    function matchControllerP7LapsPerPeriodSeeds0(logger as Test.Logger) as Boolean {
        return P7Prop.run(logger, 0, P7Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP7LapsPerPeriodSeeds1(logger as Test.Logger) as Boolean {
        return P7Prop.run(logger, P7Prop.ITERATIONS_PER_TEST, P7Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP7LapsPerPeriodSeeds2(logger as Test.Logger) as Boolean {
        return P7Prop.run(logger, 2 * P7Prop.ITERATIONS_PER_TEST, P7Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP7LapsPerPeriodSeeds3(logger as Test.Logger) as Boolean {
        return P7Prop.run(logger, 3 * P7Prop.ITERATIONS_PER_TEST, P7Prop.ITERATIONS_PER_TEST);
    }
}
