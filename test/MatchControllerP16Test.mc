// Feature: futbol-activity-tracker, Property 16: Score increment and undo
//
// For any sequence of goals and undos, `home()` and `away()` equal the counts
// in the remaining history, and `undo()` on an empty history returns false and
// changes nothing. After each step the recorder's last `setSessionFields` call
// carries the current home and away values. With score tracking off, taps
// change nothing and no score field is created.
// Validates: Requirements 12.2, 12.3, 12.4, 12.5, 12.7
//
// Each iteration wires a MatchController to the fakes and drives it with a
// random sequence of goals (home/away), undos, lock toggles, pauses/resumes,
// End Half / next Period, Stop / Summary / Resume, Save / Discard (with random
// failures), score setting toggles (mid-match and in PreMatch) and new
// Matches. An independent reference model, written from the design, keeps the
// state machine and this Match's goal history (null when score tracking was
// off at match start). After every step the test checks:
//   - scoreEnabled / homeScore / awayScore equal the model's history counts;
//   - in a Session with score on, the recorder's last session fields equal the
//     current scores; with score off, the score fields are null and the
//     Session was created without score fields (Req 12.7);
//   - an accepted goal pushes the fields once and gives one goalTick; a
//     rejected goal (score off, locked, outside a Period) touches nothing;
//   - undo returns what the model predicts; true pushes the fields once with
//     no vibration, false touches nothing;
//   - the total goalTick count equals the accepted goals.
// A second group of seeds prefills both sides close to the 255 cap (the FIT
// fields are uint8): a goal at the cap leaves the count at 255 and a later
// undo removes the last goal actually recorded. The design does not say
// whether a capped tap vibrates, so at the cap one goalTick or none is accepted.
// The rig and model classes live inside the P16Prop module to keep the
// globals count down (the test build is near the 253-member limit). Each
// iteration builds its own Prng from (base seed + iteration), so a failing
// seed replays exactly with `new Prng(seed)`. Iterations are split by seed
// range across several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP16Tests {
    (:test)
    module P16Prop {
        // Controller wired to fakes (mirrors ScoreRig).
        class P16Rig {
            var time as FakeTime;
            var rec as FakeRecorder;
            var met as FakeMetrics;
            var gps as FakeGps;
            var alr as FakeAlerts;
            var settings as SettingsModel;
            var ctl as MatchController;

            function initialize(startMs as Number, scoreOn as Boolean) {
                time = new FakeTime(startMs);
                rec = new FakeRecorder(time);
                met = new FakeMetrics(rec);
                gps = new FakeGps();
                alr = new FakeAlerts();
                settings = new SettingsModel(new MemoryStore());
                settings.load();
                settings.setScoreEnabled(scoreOn);
                ctl = new MatchController(rec, met, gps, alr, time, settings);
            }
        }

        // Reference model: state machine, lock, score setting and this Match's goal
        // history (true = home, false = away; null if score was off at match start).
        class P16Model {
            const CAP = 255;

            var state as MatchState.Id = MatchState.PRE_MATCH;
            var reason as MatchState.EndReason? = null;
            var period as Number = 0;
            var numPeriods as Number = 2;
            var endedAtHt as Boolean = false;   // Summary/SaveMenu reached by End Match in Halftime
            var locked as Boolean = false;
            var settingOn as Boolean;
            var history as Array<Boolean>? = null;
            var scoreOnAtStart as Boolean = false;
            var ticks as Number = 0;   // goalTick calls expected so far

            function initialize(scoreOn as Boolean) {
                settingOn = scoreOn;
            }

            function inSession() as Boolean {
                return state != MatchState.PRE_MATCH;
            }

            function inPeriod() as Boolean {
                return state == MatchState.PLAYING || state == MatchState.PAUSED;
            }

            // Goals per side in the history, kept alongside it so near-cap runs stay
            // fast; reset() and button() rebuild them with the history.
            var homeCount as Number = 0;
            var awayCount as Number = 0;
            var capTaps as Number = 0;   // accepted taps on a side already at the cap

            function count(side as Boolean) as Number {
                return side ? homeCount : awayCount;
            }

            function home() as Number? {
                return history == null ? null : count(true);
            }

            function away() as Number? {
                return history == null ? null : count(false);
            }

            // A goal tap the controller acts on (Req 12.2, 12.3, 7.4).
            function goalAccepted() as Boolean {
                return history != null && !locked && inPeriod();
            }

            // Records a goal unless that side is at the cap. Returns false at the cap.
            function goal(side as Boolean) as Boolean {
                var h = history as Array<Boolean>;
                if (count(side) >= CAP) {
                    capTaps++;
                    return false;
                }
                h.add(side);
                if (side) {
                    homeCount++;
                } else {
                    awayCount++;
                }
                return true;
            }

            // Undo (Req 12.4): false if no score, outside a Period or empty.
            function undo() as Boolean {
                var h = history;
                if (h == null || !inPeriod() || h.size() == 0) {
                    return false;
                }
                var last = h[h.size() - 1];
                history = h.slice(0, h.size() - 1);
                if (last) {
                    homeCount--;
                } else {
                    awayCount--;
                }
                return true;
            }

            function reset() as Void {

                endedAtHt = false;
                state = MatchState.PRE_MATCH;
                reason = null;
                period = 0;
                locked = false;
                history = null;
                homeCount = 0;
                awayCount = 0;
            }

            function button() as Void {
                switch (state) {
                    case MatchState.PRE_MATCH:
                        state = MatchState.PLAYING;
                        period = 1;
                        locked = false;
                        scoreOnAtStart = settingOn;
                        history = settingOn ? ([] as Array<Boolean>) : null;
                        homeCount = 0;
                        awayCount = 0;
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
                    reason = MatchState.STOPPED;
                    locked = false;
                }
            }

            function endHalf() as Void {
                if (!inPeriod()) {
                    return;
                }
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

            // End Match in Halftime (Req 7.8): Summary, nothing else changes.

            function endMatch() as Void {
                if (state == MatchState.HALFTIME) {
                    state = MatchState.SUMMARY;
                    reason = MatchState.ENDED_AT_HALFTIME;
                    locked = false;
                    endedAtHt = true;
                }

            }


            // After End Match, Resume returns to Halftime (Req 6.10); Number of

            // Periods is raised to Period + 1 if it was lowered to Period.

            function resumeChosen() as Void {
                if (state == MatchState.SAVE_MENU && endedAtHt) {
                    state = MatchState.HALFTIME;
                    reason = null;
                    endedAtHt = false;
                    if (numPeriods <= period) {
                        numPeriods = period + 1;
                    }
                } else if (state == MatchState.SAVE_MENU) {
                    state = MatchState.PLAYING;
                    reason = null;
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
        }

        const ITERATIONS_PER_TEST = 34;
        const STEPS = 80;
        const SEED = 160000;
        const CAP_ITERATIONS = 10;
        const CAP_STEPS = 40;
        const CAP_SEED = 161000;

        function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                      msg as String) as Boolean {
            logger.error("Property 16 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
            return false;
        }

        // Goal tap. Returns null when Property 16 holds.
        function doGoal(r as P16Rig, m as P16Model, side as Boolean) as String? {
            var calls = r.rec.calls.size();
            var n = r.rec.count("setSessionFields");
            var t = r.alr.goalTickCount;
            var accepted = m.goalAccepted();
            r.ctl.onGoal(side);
            if (!accepted) {
                if (r.rec.calls.size() != calls || r.alr.goalTickCount != t) {
                    return "rejected goal touched recorder or vibrated";
                }
                return null;
            }
            var recorded = m.goal(side);
            var dn = r.rec.count("setSessionFields") - n;
            var dt = r.alr.goalTickCount - t;
            if (recorded) {
                if (dn != 1) {
                    return "accepted goal pushed fields " + dn + " times";
                }
                if (dt != 1) {
                    return "accepted goal gave " + dt + " goalTicks";
                }
            } else if (dn < 0 || dn > 1 || dt < 0 || dt > 1) {
                // At the cap: count unchanged; one push/tick or none is allowed.
                return "goal at cap pushed " + dn + ", ticked " + dt;
            }
            m.ticks += dt;
            return null;
        }

        function doUndo(r as P16Rig, m as P16Model) as String? {
            var calls = r.rec.calls.size();
            var n = r.rec.count("setSessionFields");
            var t = r.alr.goalTickCount;
            var want = m.undo();
            var got = r.ctl.onUndoGoal();
            if (got != want) {
                return "undo returned " + got + ", model " + want;
            }
            if (r.alr.goalTickCount != t) {
                return "undo vibrated";
            }
            if (want) {
                if (r.rec.count("setSessionFields") != n + 1) {
                    return "undo pushed fields " + (r.rec.count("setSessionFields") - n) + " times";
                }
            } else if (r.rec.calls.size() != calls) {
                return "rejected undo touched the recorder";
            }
            return null;
        }

        // One random step. Returns the op description, or an error prefixed "!".
        function step(rng as Prng, r as P16Rig, m as P16Model, goalBias as Boolean) as String {
            var c = r.ctl;
            var k = rng.intIn(0, 41);
            if (goalBias && k >= 26) {
                k = rng.intIn(0, 13);   // mostly goals and undos near the cap
            }
            if (k >= 40) {
                c.onEndMatchConfirmed();
                m.endMatch();
                return "endMatch";
            } else if (k < 10) {
                var side = rng.bool();
                var err = doGoal(r, m, side);
                if (err != null) {
                    return "!goal " + (side ? "home" : "away") + ": " + err;
                }
                return "goal " + (side ? "home" : "away");
            } else if (k < 14) {
                var uerr = doUndo(r, m);
                if (uerr != null) {
                    return "!undo: " + uerr;
                }
                return "undo";
            } else if (k < 20) {
                if (m.state == MatchState.PRE_MATCH && rng.bool()) {
                    // New Match with score on or off at start.
                    var on = rng.bool();
                    c.applyScoreEnabled(on);
                    m.settingOn = on;
                }
                c.onButton();
                m.button();
                return "button";
            } else if (k < 21) {
                c.onResumeTapped();
                m.resumeTap();
                return "resumeTap";
            } else if (k < 22) {
                c.onStopTapped();
                m.stopTap();
                return "stopTap";
            } else if (k < 25) {
                c.onEndHalfConfirmed();
                m.endHalf();
                return "endHalf";
            } else if (k < 26) {
                c.onSummaryDone();
                m.summaryDone();
                return "summaryDone";
            } else if (k < 28) {
                c.onResumeChosen();
                m.resumeChosen();
                return "resumeChosen";
            } else if (k < 29) {
                var sFail = rng.intIn(0, 2) == 0;
                var h = m.home();
                var a = m.away();
                var inMenu = m.state == MatchState.SAVE_MENU;
                r.rec.failSave = sFail;
                var saved = c.onSaveChosen();
                r.rec.failSave = false;
                if (inMenu && !sFail) {
                    // Final scores reach the saved activity (Req 12.5).
                    if (!saved || !r.rec.saved || r.rec.home != h || r.rec.away != a) {
                        return "!save: saved score " + r.rec.home + "-" + r.rec.away + " != " + h + "-" + a;
                    }
                    m.reset();
                }
                return "save fail=" + sFail;
            } else if (k < 30) {
                var dFail = rng.intIn(0, 2) == 0;
                r.rec.failDiscard = dFail;
                c.onDiscardConfirmed();
                r.rec.failDiscard = false;
                if (m.state == MatchState.SAVE_MENU && !dFail) {
                    m.reset();
                }
                return "discard fail=" + dFail;
            } else if (k < 33) {
                var lk = rng.bool();
                c.setLocked(lk);
                m.setLocked(lk);
                return "setLocked " + lk;
            } else if (k < 35) {
                // Score setting toggle (mid-match: only the next Match changes).
                var son = rng.bool();
                var calls = r.rec.calls.size();
                c.applyScoreEnabled(son);
                m.settingOn = son;
                if (r.rec.calls.size() != calls) {
                    return "!scoreToggle " + son + ": touched the recorder";
                }
                return "scoreToggle " + son;
            } else if (k < 36) {
                var np = rng.intIn(1, 4);
                var min = m.state == MatchState.HALFTIME ? m.period + 1 : (m.inPeriod() ? m.period : 1);
                if (np >= min && c.applyNumPeriods(np)) {
                    m.numPeriods = np;
                }
                return "numPeriods " + np;
            }
            var ms = rng.intIn(0, 10 * 60000);
            r.time.advance(ms);
            c.tick();
            return "advance " + ms;
        }

        // Read model and recorder against the reference model.
        function compare(r as P16Rig, m as P16Model) as String? {
            var c = r.ctl;
            if (c.getState() != m.state || c.getPeriod() != m.period || c.isLocked() != m.locked) {
                return "state/period/lock " + c.getState() + "/" + c.getPeriod() + "/" + c.isLocked()
                    + " != model " + m.state + "/" + m.period + "/" + m.locked;
            }
            var h = m.home();
            var a = m.away();
            if (c.scoreEnabled() != (m.history != null)) {
                return "scoreEnabled " + c.scoreEnabled() + " != model " + (m.history != null);
            }
            if (c.homeScore() != h || c.awayScore() != a) {
                return "score " + c.homeScore() + "-" + c.awayScore() + " != model " + h + "-" + a;
            }
            var sc = c.score();
            if ((sc == null) != (m.history == null)
                    || (sc != null && (sc.home() != h || sc.away() != a))) {
                return "score() tracker disagrees with model";
            }
            if (m.inSession()) {
                var f = r.rec.createdFields;
                if (f == null || f.scoreFields != m.scoreOnAtStart) {
                    return "created score fields != score on at start (" + m.scoreOnAtStart + ")";
                }
                // Last setSessionFields carries the current scores (null when off).
                if (r.rec.home != h || r.rec.away != a) {
                    return "session fields " + r.rec.home + "-" + r.rec.away + " != " + h + "-" + a;
                }
            }
            if (r.alr.goalTickCount != m.ticks) {
                return "goalTicks " + r.alr.goalTickCount + " != accepted goals " + m.ticks;
            }
            return null;
        }

        // Starts a Match (score on) and records `h` home and `a` away goals.
        function prefill(r as P16Rig, m as P16Model, h as Number, a as Number) as String? {
            r.ctl.applyScoreEnabled(true);
            m.settingOn = true;
            r.ctl.onButton();
            m.button();
            for (var i = 0; i < h + a; i++) {
                var err = doGoal(r, m, i < h);
                if (err != null) {
                    return err;
                }
            }
            return null;
        }

        // Runs iterations [from, from + count). nearCap prefills both sides to
        // 250..255 and biases the steps toward goals and undos.
        function run(logger as Test.Logger, base as Number, from as Number, count as Number,
                     steps as Number, nearCap as Boolean) as Boolean {
            var accepted = 0;
            var undone = 0;
            var offMatches = 0;
            var capHits = 0;
            for (var it = from; it < from + count; it++) {
                var seed = base + it;
                var rng = new Prng(seed);
                var on = rng.bool();
                var r = new P16Rig(rng.intIn(0, 1000000), on);
                var m = new P16Model(on);
                var np = rng.intIn(1, 4);
                if (r.ctl.applyNumPeriods(np)) {
                    m.numPeriods = np;
                }
                if (nearCap) {
                    var err0 = prefill(r, m, rng.intIn(250, 255), rng.intIn(250, 255));
                    if (err0 != null) {
                        return fail(logger, seed, 0, "prefill", err0);
                    }
                }
                for (var s = 1; s <= steps; s++) {
                    var ticksBefore = m.ticks;
                    var hist = m.history;
                    var sizeBefore = hist == null ? -1 : hist.size();
                    var startedOff = m.state == MatchState.PRE_MATCH;
                    var op = step(rng, r, m, nearCap);
                    if (op.find("!") == 0) {
                        return fail(logger, seed, s, op.substring(1, op.length()) as String, "step check");
                    }
                    var err = compare(r, m);
                    if (err != null) {
                        return fail(logger, seed, s, op, err);
                    }
                    accepted += m.ticks - ticksBefore;
                    if (op.equals("undo") && hist != null && m.history != null
                            && (m.history as Array<Boolean>).size() < sizeBefore) {
                        undone++;
                    }
                    if (startedOff && m.inSession() && m.history == null) {
                        offMatches++;
                    }
                }
                capHits += m.capTaps;
            }
            // Guard against a vacuous run.
            if (accepted == 0 || undone == 0 || (!nearCap && offMatches == 0) || (nearCap && capHits == 0)) {
                logger.error("Property 16: vacuous run for seeds " + (base + from) + ".." + (base + from + count - 1)
                    + ": goals " + accepted + ", undos " + undone + ", score-off matches " + offMatches
                    + ", cap hits " + capHits);
                return false;
            }
            logger.debug("Property 16: goals " + accepted + ", undos " + undone + ", score-off matches "
                + offMatches + ", cap hits " + capHits);
            return true;
        }
    }

    (:test)
    function matchControllerP16ScoreUndoSeeds0(logger as Test.Logger) as Boolean {
        return P16Prop.run(logger, P16Prop.SEED, 0, P16Prop.ITERATIONS_PER_TEST, P16Prop.STEPS, false);
    }

    (:test)
    function matchControllerP16ScoreUndoSeeds1(logger as Test.Logger) as Boolean {
        return P16Prop.run(logger, P16Prop.SEED, P16Prop.ITERATIONS_PER_TEST, P16Prop.ITERATIONS_PER_TEST,
            P16Prop.STEPS, false);
    }

    (:test)
    function matchControllerP16ScoreUndoSeeds2(logger as Test.Logger) as Boolean {
        return P16Prop.run(logger, P16Prop.SEED, 2 * P16Prop.ITERATIONS_PER_TEST, P16Prop.ITERATIONS_PER_TEST,
            P16Prop.STEPS, false);
    }

    (:test)
    function matchControllerP16ScoreUndoNearCap(logger as Test.Logger) as Boolean {
        return P16Prop.run(logger, P16Prop.CAP_SEED, 0, P16Prop.CAP_ITERATIONS, P16Prop.CAP_STEPS, true);
    }
}
