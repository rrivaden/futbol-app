// Feature: futbol-activity-tracker, Property 1: State machine validity
//
// For any sequence of intents applied from PreMatch, the controller's state
// after each step is the target given by the state diagram, if
// MatchState.allows(state, intent) was true; otherwise state, period, clock
// and recorder calls are unchanged.
// Validates: Requirements 1.2, 2.1, 2.6, 2.7, 4.4, 4.7, 4.8, 6.1, 6.4, 6.10, 7.1, 7.7, 7.8
//
// Each seed drives a MatchController (wired to the fakes) through a random
// sequence of intents, including ones not valid in the current state, time
// advances (0-600 s), ticks, lock on/off, settings changes and onAppExit, with
// random create/save/discard failures. An independent reference model, written
// from design.md's state diagram (not from MatchState.allows), predicts the
// state, Period, endReason, Match Clock and lock after every step. A no-op
// (intent not valid in the state, or a tap while locked) must also leave the
// recorder call log untouched. Failures log the seed, step and op; a seed
// replays with P1Run.runSeed(logger, seed, P1Run.STEPS, [0, 0, 0, 0, 0, 0]).
//
// extra-time-and-penalties task 5.12 (Req 2.8, 11.3): about a third of the
// seeds turn Knockout on before the first kickoff. Those seeds also apply,
// before some steps, a random Full-Time Decision or Shootout intent drawn
// from a separate Prng(seed + P1Run.KO_OFFSET), and the reference model
// covers FULL_TIME (End half at p == n with Knockout on, or at p == n + 2),
// Extra time (HALFTIME, p unchanged, then p + 1 and p + 2 with the ET
// Length as Period Length), End match (FINISHED), Penalties, Kicks, Undo
// kick and End shootout (ENDED_AT_SHOOTOUT, Resume back to SHOOTOUT), and
// Number of Periods frozen after Extra time. Knockout-off seeds draw the
// same main sequence as before and take the same reference paths.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP1Tests {
    // Controller wired to fakes, plus the reference model.
    (:test)
    class P1Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        // Reference model (design.md state diagram and "Controller state").
        var rState as MatchState.Id = MatchState.PRE_MATCH;
        var rPeriod as Number = 0;
        var rEnd as MatchState.EndReason? = null;
        var rLocked as Boolean = false;
        var rNumPeriods as Number = 2;     // SettingsModel default
        var rClockAcc as Number = 0;
        var rClockRunning as Boolean = false;
        var rClockStart as Number = 0;
        // Knockout (extra-time-and-penalties task 5.12). rKnockout is the
        // setting, fixed per seed; rEtPlayed is set by Extra time; rKicks is
        // the Shootout's Kick list (true = home), null with no Shootout.
        var rKnockout as Boolean = false;
        var rEtPlayed as Boolean = false;
        var rKicks as Array<Boolean>? = null;

        function initialize() {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }

        // ---- Reference clock ----
        function rClock() as Number {
            return rClockAcc + (rClockRunning ? time.nowMs() - rClockStart : 0);
        }

        function rClockReset() as Void {
            rClockAcc = 0;
            rClockRunning = false;
        }

        function rClockStartRun() as Void {
            if (!rClockRunning) {
                rClockRunning = true;
                rClockStart = time.nowMs();
            }
        }

        function rClockStop() as Void {
            if (rClockRunning) {
                rClockAcc += time.nowMs() - rClockStart;
                rClockRunning = false;
            }
        }

        function rInPeriod() as Boolean {
            return rState == MatchState.PLAYING || rState == MatchState.PAUSED;
        }

        // Back to PreMatch (Save, Discard, app exit).
        function rToPreMatch() as Void {
            rState = MatchState.PRE_MATCH;
            rPeriod = 0;
            rEnd = null;
            rLocked = false;
            rClockReset();
            rEtPlayed = false;
            rKicks = null;
        }

        function rToSummary(reason as MatchState.EndReason) as Void {
            rState = MatchState.SUMMARY;
            rEnd = reason;
            rLocked = false;
        }

        // Lowest Number of Periods allowed now (design Assumption 8, Req 8.5).
        // Number of Periods is frozen once Extra time was chosen and in
        // FULL_TIME / SHOOTOUT (Req 11.8). Always false with Knockout off.
        function rNumPeriodsFrozen() as Boolean {
            return rEtPlayed || rState == MatchState.FULL_TIME || rState == MatchState.SHOOTOUT;
        }

        function rMinNumPeriods() as Number {
            if (rInPeriod() || rState == MatchState.SUMMARY || rState == MatchState.SAVE_MENU
                    || rState == MatchState.FULL_TIME || rState == MatchState.SHOOTOUT) {
                return rPeriod;
            }
            if (rState == MatchState.HALFTIME) {
                return rPeriod + 1;
            }
            return 1;
        }

        // ---- Reference transitions. Each returns true if the intent has a
        // transition (or in-state action) in the diagram, false for a no-op. ----

        function rButton() as Boolean {
            switch (rState) {
                case MatchState.PRE_MATCH:
                    if (!rec.failCreate) {
                        rState = MatchState.PLAYING;
                        rPeriod = 1;
                        rEnd = null;
                        rLocked = false;
                        rClockReset();
                        rClockStartRun();
                        rEtPlayed = false;
                        rKicks = null;
                    }
                    return true;
                case MatchState.PLAYING:
                    rState = MatchState.PAUSED;
                    return true;
                case MatchState.PAUSED:
                    rState = MatchState.PLAYING;
                    return true;
                case MatchState.HALFTIME:
                    rState = MatchState.PLAYING;
                    rPeriod += 1;
                    rClockReset();
                    rClockStartRun();
                    return true;
                case MatchState.SUMMARY:
                    rState = MatchState.SAVE_MENU;
                    return true;
            }
            return false;   // SaveMenu: the button has no transition
        }

        // Paused-screen taps; ignored while locked (Req 2.9).
        function rResumeTap() as Boolean {
            if (rState != MatchState.PAUSED || rLocked) {
                return false;
            }
            rState = MatchState.PLAYING;
            return true;
        }

        function rStopTap() as Boolean {
            if (rState != MatchState.PAUSED || rLocked) {
                return false;
            }
            rToSummary(MatchState.STOPPED);   // clock keeps running (Req 6.7)
            return true;
        }

        function rEndHalf() as Boolean {
            if (!rInPeriod()) {
                return false;
            }
            rClockStop();
            // Knockout read now (Req 1.11): FULL_TIME after the last
            // regulation half with Knockout on, or after the 2nd ET Half;
            // HALFTIME before the last regulation half or after the 1st ET
            // Half. Knockout off never has p > n, so the rest is as before.
            if (rPeriod == rNumPeriods + 2 || (rPeriod == rNumPeriods && rKnockout)) {
                rState = MatchState.FULL_TIME;   // lock kept, as in Halftime
            } else if (rPeriod < rNumPeriods || rPeriod == rNumPeriods + 1) {
                rState = MatchState.HALFTIME;
            } else {
                rToSummary(MatchState.FINISHED);
            }
            return true;
        }

        // Full-Time Decision and Shootout intents (Knockout seeds only).
        function rExtraTime() as Boolean {
            if (rState != MatchState.FULL_TIME || rPeriod != rNumPeriods) {
                return false;
            }
            rState = MatchState.HALFTIME;   // ET Break, Period unchanged
            rEtPlayed = true;
            return true;
        }

        function rPenalties() as Boolean {
            if (rState != MatchState.FULL_TIME) {
                return false;
            }
            rState = MatchState.SHOOTOUT;
            rKicks = [] as Array<Boolean>;
            return true;
        }

        function rFullTimeEndMatch() as Boolean {
            if (rState != MatchState.FULL_TIME) {
                return false;
            }
            rToSummary(MatchState.FINISHED);
            return true;
        }

        // A Kick is ignored while locked and at 30 Kicks for the team.
        function rKick(home as Boolean) as Boolean {
            var ks = rKicks;
            if (rState != MatchState.SHOOTOUT || rLocked || ks == null) {
                return false;
            }
            var n = 0;
            for (var i = 0; i < ks.size(); i++) {
                if (ks[i] == home) {
                    n++;
                }
            }
            if (n >= 30) {
                return false;
            }
            ks.add(home);
            return true;
        }

        function rUndoKick() as Boolean {
            var ks = rKicks;
            if (rState != MatchState.SHOOTOUT || ks == null || ks.size() == 0) {
                return false;
            }
            rKicks = ks.slice(0, ks.size() - 1);   // most recent Kick of either team
            return true;
        }

        function rEndShootout() as Boolean {
            if (rState != MatchState.SHOOTOUT) {
                return false;
            }
            rToSummary(MatchState.ENDED_AT_SHOOTOUT);
            return true;
        }

        function rSummaryDone() as Boolean {
            if (rState != MatchState.SUMMARY) {
                return false;
            }
            rState = MatchState.SAVE_MENU;
            return true;
        }

        // Save / Discard confirmed: PreMatch on success, stay in SaveMenu on failure.
        function rSaveOrDiscard(fails as Boolean) as Boolean {
            if (rState != MatchState.SAVE_MENU) {
                return false;
            }
            if (!fails) {
                rToPreMatch();
            }
            return true;
        }

        // End Match confirmed in Halftime: Summary(ENDED_AT_HALFTIME); the
        // clock is already frozen, Period unchanged (Req 7.8).
        // In FULL_TIME (Knockout seeds only) it is the Decision's End match:
        // Summary(FINISHED).
        function rEndMatch() as Boolean {
            if (rState == MatchState.FULL_TIME) {
                return rFullTimeEndMatch();
            }
            if (rState != MatchState.HALFTIME) {
                return false;
            }
            rToSummary(MatchState.ENDED_AT_HALFTIME);
            return true;
        }
        function rResumeChosen() as Boolean {
            if (rState != MatchState.SAVE_MENU) {
                return false;
            }
            if (rEnd == MatchState.ENDED_AT_HALFTIME) {
                // Back to Halftime after the same Period (Req 6.10); Number of
                // Periods raised to Period + 1 if it was lowered to Period.
                rState = MatchState.HALFTIME;
                rEnd = null;
                // No raise in the ET Break / ET Halftime (Req 11.8).
                if (!rEtPlayed && rNumPeriods <= rPeriod) {
                    rNumPeriods = rPeriod + 1;
                }
                return true;
            }
            if (rEnd == MatchState.ENDED_AT_SHOOTOUT) {
                rState = MatchState.SHOOTOUT;   // Kicks kept, clock stays frozen
                rEnd = null;
                return true;
            }
            if (rEnd == MatchState.FINISHED) {
                rClockStartRun();   // continues from the frozen value (Req 6.8)
            }
            rState = MatchState.PLAYING;
            rEnd = null;
            return true;
        }

        // Goal taps: in a Period only, ignored while locked. No state change.
        function rGoal() as Boolean {
            return rInPeriod() && !rLocked;
        }

        function rUndo() as Boolean {
            return rInPeriod();
        }

        function rSetLocked(on as Boolean) as Void {
            if (on && !(rInPeriod() || rState == MatchState.HALFTIME || rState == MatchState.SHOOTOUT)) {
                return;
            }
            rLocked = on;
        }

        function rAppExit() as Void {
            if (rState != MatchState.PRE_MATCH) {
                rToPreMatch();
            }
        }
    }

    (:test)
    module P1Run {
        const STEPS = 30;
        const SEED_BASE = 1000;
        const OP_COUNT = 24;
        const KO_OFFSET = 500000;
        const KO_NAMES = ["extraTime", "penalties", "kick", "kick", "kick", "undoKick", "endShootout",
            "fullTimeEndMatch"];

        const NAMES = ["button", "button", "button", "button", "resumeTap", "stopTap", "endHalf", "endHalf",
            "summaryDone", "save", "discard", "resumeChosen", "goal", "undo", "tick", "advance", "advance",
            "lockOn", "lockOff", "numPeriods", "halfLength", "scoreEnabled", "appExit", "endMatch"];

        // Runs seeds [from, to). Returns false if any seed fails.
        function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
            var ok = true;
            var visited = [0, 0, 0, 0, 0, 0, 0, 0] as Array<Number>;
            for (var s = from; s < to; s++) {
                ok = runSeed(logger, SEED_BASE + s, STEPS, visited) && ok;
            }
            logger.debug("P1 states visited (Pre,Play,Paused,Half,Summary,SaveMenu,FullTime,Shootout): "
                + visited);
            return ok;
        }

        function runSeed(logger as Test.Logger, seed as Number, steps as Number, visited as Array<Number>) as Boolean {
            var p = new Prng(seed);
            var r = new P1Rig();
            // Knockout on in about a third of the seeds (task 5.12), decided
            // and driven by a separate Prng so Knockout-off seeds draw exactly
            // the main sequence they drew before.
            var ko = new Prng(seed + KO_OFFSET);
            r.rKnockout = ko.intIn(0, 2) == 0;
            if (r.rKnockout) {
                r.ctl.applyKnockout(true);
            }
            for (var step = 0; step < steps; step++) {
                if (r.rKnockout && ko.intIn(0, 2) == 0) {
                    var kerr = stepKo(r, ko);
                    if (kerr != null) {
                        logger.error("P1 seed=" + seed + " step=" + step + " (Knockout): " + kerr);
                        return false;
                    }
                }
                // Occasional failure injection.
                r.rec.failCreate = p.intIn(0, 5) == 0;
                r.rec.failSave = p.intIn(0, 3) == 0;
                r.rec.failDiscard = p.intIn(0, 3) == 0;

                var op = p.intIn(0, OP_COUNT - 1);
                var arg = p.intIn(0, 61);
                var flag = p.bool();
                var err = step1(r, op, arg, flag, p);
                if (err != null) {
                    logger.error("P1 seed=" + seed + " step=" + step + " op=" + NAMES[op] + " arg=" + arg
                        + " flag=" + flag + ": " + err);
                    return false;
                }
                var st = r.ctl.getState() as Number;
                if (st >= 0 && st < visited.size()) {
                    visited[st] += 1;
                }
            }
            return true;
        }

        // Applies one op to controller and reference model; returns an error
        // message or null.
        function step1(r as P1Rig, op as Number, arg as Number, flag as Boolean, p as Prng) as String? {
            var c = r.ctl;
            var before = snap(r);
            var acted = true;        // false: the reference says this op is a no-op
            var intent = true;       // op is a state-machine intent (no-op check applies)
            var err = null;

            if (op <= 3) {
                acted = r.rButton();
                c.onButton();
            } else if (op == 4) {
                acted = r.rResumeTap();
                c.onResumeTapped();
            } else if (op == 5) {
                acted = r.rStopTap();
                c.onStopTapped();
            } else if (op <= 7) {
                acted = r.rEndHalf();
                c.onEndHalfConfirmed();
            } else if (op == 8) {
                acted = r.rSummaryDone();
                c.onSummaryDone();
            } else if (op == 9) {
                var willFail = r.rec.failSave;
                acted = r.rSaveOrDiscard(willFail);
                var res = c.onSaveChosen();
                if (res != (acted && !willFail)) {
                    err = "onSaveChosen returned " + res;
                }
            } else if (op == 10) {
                var willFail = r.rec.failDiscard;
                acted = r.rSaveOrDiscard(willFail);
                var res = c.onDiscardConfirmed();
                if (res != (acted && !willFail)) {
                    err = "onDiscardConfirmed returned " + res;
                }
            } else if (op == 11) {
                acted = r.rResumeChosen();
                c.onResumeChosen();
            } else if (op == 12) {
                acted = r.rGoal();
                c.onGoal(flag);
            } else if (op == 13) {
                acted = r.rUndo();
                c.onUndoGoal();
            } else if (op == 23) {
                acted = r.rEndMatch();
                c.onEndMatchConfirmed();
            } else {
                intent = false;
                if (op == 14) {
                    c.tick();
                } else if (op <= 16) {
                    r.time.advance(arg * 10000);   // 0..610 s
                } else if (op == 17) {
                    r.rSetLocked(true);
                    c.setLocked(true);
                } else if (op == 18) {
                    r.rSetLocked(false);
                    c.setLocked(false);
                } else if (op == 19) {
                    var v = arg % 6;               // 0..5, includes invalid values
                    var expect = v >= 1 && v <= 4 && v >= r.rMinNumPeriods() && !r.rNumPeriodsFrozen();
                    var res = c.applyNumPeriods(v);
                    if (res != expect) {
                        err = "applyNumPeriods(" + v + ") returned " + res + ", min " + r.rMinNumPeriods();
                    }
                    if (expect) {
                        r.rNumPeriods = v;
                    }
                } else if (op == 20) {
                    c.applyHalfLength(arg);        // 0..61, includes invalid values
                } else if (op == 21) {
                    c.applyScoreEnabled(flag);
                } else if (op == 22 && p.intIn(0, 2) == 0) {   // appExit, kept rare
                    r.rAppExit();
                    c.onAppExit();
                }
            }
            if (err != null) {
                return err;
            }
            err = compare(r);
            if (err != null) {
                return err;
            }
            // A no-op intent leaves state, period, clock and recorder calls unchanged.
            if (intent && !acted) {
                var after = snap(r);
                var names = ["state", "period", "clock", "recorder calls"];
                for (var i = 0; i < before.size(); i++) {
                    if (before[i] != after[i]) {
                        return "no-op changed " + names[i] + ": " + before[i] + " -> " + after[i];
                    }
                }
            }
            return null;
        }

        function snap(r as P1Rig) as Array<Number> {
            return [r.ctl.getState() as Number, r.ctl.getPeriod(), r.ctl.clockMs(), r.rec.calls.size()]
                as Array<Number>;
        }

        // Controller read model vs reference model.
        function compare(r as P1Rig) as String? {
            var c = r.ctl;
            if (c.getState() != r.rState) {
                return "state " + c.getState() + ", expected " + r.rState;
            }
            if (c.getPeriod() != r.rPeriod) {
                return "period " + c.getPeriod() + ", expected " + r.rPeriod;
            }
            if (c.endReason() != r.rEnd) {
                return "endReason " + c.endReason() + ", expected " + r.rEnd;
            }
            if (c.clockMs() != r.rClock()) {
                return "clock " + c.clockMs() + ", expected " + r.rClock();
            }
            if (c.isLocked() != r.rLocked) {
                return "locked " + c.isLocked() + ", expected " + r.rLocked;
            }
            if (r.settings.numPeriods() != r.rNumPeriods) {
                return "numPeriods " + r.settings.numPeriods() + ", expected " + r.rNumPeriods;
            }
            // Button prompt guard (Req 7.7): Playing and clock >= Period
            // Length (the ET Length in an ET Half, Req 2.5; Knockout off
            // never has p > n, so the Half Length as before).
            var lenMin = r.rPeriod > r.rNumPeriods ? r.settings.etLength() : r.settings.halfLength();
            var due = r.rState == MatchState.PLAYING && r.rClock() >= lenMin * 60000;
            if (c.endHalfDue() != due) {
                return "endHalfDue " + c.endHalfDue() + ", expected " + due;
            }
            if (r.rKnockout) {
                if (c.etPlayed() != r.rEtPlayed) {
                    return "etPlayed " + c.etPlayed() + ", expected " + r.rEtPlayed;
                }
                var sh = c.shootout();
                var ks = r.rKicks;
                if ((sh == null) != (ks == null)) {
                    return "shootout " + sh + ", expected " + ks;
                }
                if (sh != null && ks != null) {
                    var kh = 0;
                    for (var i = 0; i < ks.size(); i++) {
                        if (ks[i]) {
                            kh++;
                        }
                    }
                    if (sh.kicks(true) != kh || sh.kicks(false) != ks.size() - kh) {
                        return "Kicks " + sh.kicks(true) + "/" + sh.kicks(false) + ", expected " + kh + "/"
                            + (ks.size() - kh);
                    }
                }
            }
            return null;
        }

        // One Knockout intent (Knockout seeds only, drawn from the separate
        // Prng ko): Extra time, Penalties, Kick (most often), Undo kick, End
        // shootout or the Decision's End match, valid or not in the current
        // state. Same reference and no-op checks as step1.
        function stepKo(r as P1Rig, ko as Prng) as String? {
            var c = r.ctl;
            var before = snap(r);
            var acted = true;
            var op = ko.intIn(0, 7);
            var err = null;
            if (op == 0) {
                acted = r.rExtraTime();
                c.onExtraTimeChosen();
            } else if (op == 1) {
                acted = r.rPenalties();
                c.onPenaltiesChosen();
            } else if (op <= 4) {
                var home = ko.bool();
                acted = r.rKick(home);
                c.onKick(home, ko.bool());
            } else if (op == 5) {
                acted = r.rUndoKick();
                var res = c.onUndoKick();
                if (res != acted) {
                    err = "onUndoKick returned " + res;
                }
            } else if (op == 6) {
                acted = r.rEndShootout();
                c.onEndShootoutConfirmed();
            } else {
                acted = r.rFullTimeEndMatch();
                c.onFullTimeEndMatch();
            }
            if (err == null) {
                err = compare(r);
            }
            if (err == null && !acted) {
                var after = snap(r);
                for (var i = 0; i < before.size(); i++) {
                    if (before[i] != after[i]) {
                        err = "no-op changed snapshot field " + i + ": " + before[i] + " -> " + after[i];
                        break;
                    }
                }
            }
            if (err != null) {
                return "ko op " + KO_NAMES[op] + ": " + err;
            }
            return null;
        }
    }

    (:test)
    function matchControllerP1StateMachineSeeds0to24(logger as Test.Logger) as Boolean {
        return P1Run.runRange(logger, 0, 25);
    }

    (:test)
    function matchControllerP1StateMachineSeeds25to49(logger as Test.Logger) as Boolean {
        return P1Run.runRange(logger, 25, 50);
    }

    (:test)
    function matchControllerP1StateMachineSeeds50to74(logger as Test.Logger) as Boolean {
        return P1Run.runRange(logger, 50, 75);
    }

    (:test)
    function matchControllerP1StateMachineSeeds75to99(logger as Test.Logger) as Boolean {
        return P1Run.runRange(logger, 75, 100);
    }
}
