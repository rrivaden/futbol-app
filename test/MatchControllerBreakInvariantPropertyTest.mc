import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerBreakInvariantPropertyTests {
    // Property 10 (extra-time-and-penalties task 5.8; Req 1.8, 2.2, 5.9). One
    // iteration: a Knockout Match driven by its observed state. Each Period
    // kicks off, takes a few random steps and ends with End half (Knockout
    // forced on first). In every Break (HALFTIME of any kind, FULL_TIME,
    // SHOOTOUT) random allowed intents are applied: ticks with time advances,
    // settings changes, lock toggles, Kicks and undo kick, and goals, undo goal
    // and Extra time that must be ignored. After each step, and across the
    // FULL_TIME -> HALFTIME / SHOOTOUT transitions: Session timer running (it
    // runs from kickoff to Summary, in-match-focus-loss-hardening design
    // section 1), GPS off, Match Clock and Match score unchanged, per-Period
    // stats unchanged, no end-of-half alert, and the only new recorder calls
    // are setSessionFields / setKnockoutFields (so no start / stop in a Break).
    const SEED_BASE = 58000;
    const MAX_PERIODS = 12;   // loop bound (Number of Periods is at most 4, + 2 ET)

    (:test)
    class BiRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var forceEt as Boolean;
        // Coverage of the Break kinds.
        var sawHt as Boolean = false;
        var sawEtBreak as Boolean = false;
        var sawEtHt as Boolean = false;
        var sawFtReg as Boolean = false;
        var sawFtEt as Boolean = false;
        var sawShootout as Boolean = false;

        // Snapshot taken before each Break step.
        var nCalls as Number = 0;
        var clock as Number = 0;
        var home as Number? = null;
        var away as Number? = null;
        var nStats as Number = 0;
        var lastPlaying as Number = 0;
        var alerts as Number = 0;
        var alertsCtl as Number = 0;

        function initialize(s as Number, lg as Test.Logger, force as Boolean) {
            seed = s;
            logger = lg;
            forceEt = force;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            alr = new FakeAlerts();
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, alr, time, settings);
            ctl.applyScoreEnabled(rng.next() % 4 != 0);
            ctl.applyKnockout(true);
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " step " + step + " state " + ctl.getState()
                + " period " + ctl.getPeriod() + ": " + msg);
            return false;
        }

        function snap() as Void {
            nCalls = rec.calls.size();
            clock = ctl.clockMs();
            home = ctl.homeScore();
            away = ctl.awayScore();
            var ps = ctl.periodStats();
            nStats = ps.size();
            lastPlaying = nStats > 0 ? ps[nStats - 1].playingMs : 0;
            alerts = alr.endOfHalfCount;
            alertsCtl = ctl.alertCount();
        }

        function check(what as String) as Boolean {
            if (!rec.started) {
                return fail(what + ": Session timer stopped");
            }
            if (gps.enabled) {
                return fail(what + ": GPS on");
            }
            if (ctl.clockMs() != clock) {
                return fail(what + ": clock " + clock + " -> " + ctl.clockMs());
            }
            if (ctl.homeScore() != home || ctl.awayScore() != away) {
                return fail(what + ": score " + home + "-" + away + " -> "
                    + ctl.homeScore() + "-" + ctl.awayScore());
            }
            for (var i = nCalls; i < rec.calls.size(); i++) {
                var c = rec.calls[i];
                if (!c.equals("setSessionFields") && !c.equals("setKnockoutFields")) {
                    return fail(what + ": recorder call " + c);
                }
            }
            var ps = ctl.periodStats();
            if (ps.size() != nStats) {
                return fail(what + ": periodStats size " + nStats + " -> " + ps.size());
            }
            if (nStats > 0 && ps[nStats - 1].playingMs != lastPlaying) {
                return fail(what + ": last playingMs " + lastPlaying + " -> "
                    + ps[nStats - 1].playingMs);
            }
            if (alr.endOfHalfCount != alerts || ctl.alertCount() != alertsCtl) {
                return fail(what + ": end-of-half alert");
            }
            return true;
        }

        // One random allowed (or ignored) intent in a Break.
        function breakIntent() as String {
            var a = rng.next() % 12;
            switch (a) {
                case 0:
                case 1:
                    time.advance(1000 * (rng.next() % 900));
                    ctl.tick();
                    return "tick";
                case 2:
                    ctl.applyHalfLength(1 + rng.next() % 60);
                    return "halfLength";
                case 3:
                    ctl.applyEtLength(1 + rng.next() % 30);
                    return "etLength";
                case 4:
                    ctl.applyPosition(rng.next() % 5);
                    return "position";
                case 5:
                    ctl.applyNumPeriods(1 + rng.next() % 4);
                    return "numPeriods";
                case 6:
                    ctl.applyKnockout(rng.next() % 2 == 0);
                    ctl.applyScoreEnabled(rng.next() % 2 == 0);
                    ctl.applyClockDown(rng.next() % 2 == 0);
                    return "toggles";
                case 7:
                    ctl.setLocked(!ctl.isLocked());
                    return "lock";
                case 8:
                    ctl.onKick(rng.next() % 2 == 0, rng.next() % 2 == 0);
                    return "kick";
                case 9:
                    ctl.onUndoKick();
                    return "undoKick";
                case 10:
                    ctl.onGoal(rng.next() % 2 == 0);
                    return "goal";
                default:
                    if (rng.next() % 2 == 0) {
                        ctl.onUndoGoal();
                        return "undoGoal";
                    }
                    if (ctl.getState() != MatchState.FULL_TIME) {
                        ctl.onExtraTimeChosen();   // ignored outside FULL_TIME
                    }
                    return "extraTime";
            }
        }

        function breakSteps() as Boolean {
            var st = ctl.getState();
            var steps = 3 + rng.next() % 8;
            for (var i = 0; i < steps; i++) {
                step++;
                snap();
                var what = breakIntent();
                if (ctl.getState() != st) {
                    return fail(what + ": state changed to " + ctl.getState());
                }
                if (!check(what)) {
                    return false;
                }
            }
            ctl.setLocked(false);
            return true;
        }

        function playSteps() as Boolean {
            var steps = rng.next() % 5;
            for (var i = 0; i < steps; i++) {
                step++;
                var a = rng.next() % 4;
                if (a <= 1) {
                    time.advance(1000 * (rng.next() % 600));
                    ctl.tick();
                } else if (a == 2) {
                    ctl.onButton();   // pause toggle
                } else {
                    ctl.onGoal(rng.next() % 2 == 0);
                }
            }
            return true;
        }

        function run() as Boolean {
            for (var k = 0; k < MAX_PERIODS * 2; k++) {
                step++;
                var st = ctl.getState();
                if (st == MatchState.PRE_MATCH || st == MatchState.HALFTIME) {
                    ctl.onButton();   // kickoff (the only start / addLap outside a Period)
                    if (ctl.getState() != MatchState.PLAYING) {
                        return fail("kickoff");
                    }
                    playSteps();
                    ctl.applyKnockout(true);
                    ctl.onEndHalfConfirmed();
                    st = ctl.getState();
                    if (st == MatchState.HALFTIME) {
                        var bk = ctl.breakKind();
                        sawHt = sawHt || bk == Periods.BREAK_HALF_TIME;
                        sawEtBreak = sawEtBreak || bk == Periods.BREAK_ET;
                        sawEtHt = sawEtHt || bk == Periods.BREAK_ET_HALF_TIME;
                    } else if (st != MatchState.FULL_TIME) {
                        return fail("End half with Knockout on");
                    }
                    if (!breakSteps()) {
                        return false;
                    }
                } else if (st == MatchState.FULL_TIME) {
                    var et = ctl.offersExtraTime();
                    sawFtReg = sawFtReg || et;
                    sawFtEt = sawFtEt || !et;
                    snap();
                    if (et && (forceEt || rng.next() % 4 != 0)) {
                        ctl.onExtraTimeChosen();
                        if (ctl.getState() != MatchState.HALFTIME
                                || ctl.breakKind() != Periods.BREAK_ET) {
                            return fail("Extra time not accepted");
                        }
                        sawEtBreak = true;
                        if (!check("extraTimeChosen") || !breakSteps()) {
                            return false;
                        }
                    } else {
                        ctl.onPenaltiesChosen();
                        if (ctl.getState() != MatchState.SHOOTOUT) {
                            return fail("Penalties not accepted");
                        }
                        sawShootout = true;
                        if (!check("penaltiesChosen") || !breakSteps()) {
                            return false;
                        }
                        ctl.onEndShootoutConfirmed();
                        if (ctl.getState() != MatchState.SUMMARY) {
                            return fail("End shootout");
                        }
                        return true;
                    }
                } else {
                    return fail("unexpected state");
                }
            }
            return fail("loop ended without Summary");
        }
    }

    // Runs seeds [from, to); the first seed takes the Extra time path, so
    // every Break kind is reached in every range.
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        var cov = [false, false, false, false, false, false];
        for (var i = from; i < to; i++) {
            var r = new BiRun(SEED_BASE + i, logger, i == from);
            if (!r.run()) {
                ok = false;
            }
            cov[0] = cov[0] || r.sawHt;
            cov[1] = cov[1] || r.sawEtBreak;
            cov[2] = cov[2] || r.sawEtHt;
            cov[3] = cov[3] || r.sawFtReg;
            cov[4] = cov[4] || r.sawFtEt;
            cov[5] = cov[5] || r.sawShootout;
        }
        for (var j = 0; j < cov.size(); j++) {
            if (!cov[j]) {
                logger.error("seeds " + from + ".." + to + " coverage gap " + j);
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 10: Nothing is recorded outside a Period
    (:test)
    function breakInvariantA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 34);
    }

    // Feature: extra-time-and-penalties, Property 10: Nothing is recorded outside a Period
    (:test)
    function breakInvariantB(logger as Test.Logger) as Boolean {
        return runRange(logger, 34, 67);
    }

    // Feature: extra-time-and-penalties, Property 10: Nothing is recorded outside a Period
    (:test)
    function breakInvariantC(logger as Test.Logger) as Boolean {
        return runRange(logger, 67, 100);
    }
}
