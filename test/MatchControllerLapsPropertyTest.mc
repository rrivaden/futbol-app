import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerLapsPropertyTests {
    // Property 11 (extra-time-and-penalties task 5.9; Req 2.2, 7.1, 7.2, 8.1,
    // 8.8, 8.11, 11.8). One iteration: a Match with Knockout on or off, driven
    // by its observed state towards a target end path (seed index mod 6): Save
    // after FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT or STOPPED, or app
    // exit in FULL_TIME or SHOOTOUT. Extra time is chosen or not, and 0..2
    // Resume round trips are taken from the Save menu. Checks:
    //   - at Save / exit, FakeRecorder.closedLaps has k = Last Played Period
    //     entries with periods 1..k in order, each with the stoppage of that
    //     Period against its own length (Half or ET Length); addLap was
    //     called k - 1 times; the last num_periods written is 2;
    //   - in Summary and SAVE_MENU, periodStats() has k records with periods
    //     1..k whose playingMs sum to totalPlayingMs() and to the time
    //     spent in PLAYING (P4-style model; in-match-focus-loss-hardening
    //     3.9), and the Session timer is at least that sum;
    //   - the Shootout adds no lap, and Number of Periods changes are
    //     rejected after Extra time and in FULL_TIME / SHOOTOUT.
    const SEED_BASE = 59000;
    const MAX_STEPS = 80;
    const N = 2;   // Number of Periods (forced by FutbolApp.onStart)

    (:test)
    class LpRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var target as Number;
        var halfLen as Number;
        var etLen as Number;
        var wantResumes as Number;
        var ko as Boolean;
        var resumes as Number = 0;
        var expStop as Array<Number>;
        // Final path taken (0..5 as the targets), -1 until done.
        var endedVia as Number = -1;
        var sawEt as Boolean = false;
        // Time spent in PLAYING (P4-style Playing Time model).
        var playMs as Number = 0;

        function initialize(s as Number, lg as Test.Logger, t as Number) {
            seed = s;
            logger = lg;
            target = t;
            rng = new Prng(s);
            expStop = [0, 0, 0, 0, 0, 0] as Array<Number>;
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(),
                time, settings);
            halfLen = rng.intIn(1, 45);
            etLen = rng.intIn(1, halfLen);   // ET Length is 1..Half Length
            wantResumes = rng.next() % 3;
            ctl.applyHalfLength(halfLen);
            ctl.applyEtLength(etLen);
            ctl.applyScoreEnabled(rng.bool());
            // Targets 2, 4 and 5 need FULL_TIME, so Knockout on.
            ko = t == 2 || t == 4 || t == 5 || rng.bool();
            ctl.applyKnockout(ko);
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " target " + target + " step " + step + " state "
                + ctl.getState() + " period " + ctl.getPeriod() + ": " + msg);
            return false;
        }

        // Stoppage of Period p at Match Clock c, against the test's own lengths.
        function stopSec(p as Number, c as Number) as Number {
            var len = p > N ? etLen : halfLen;
            var d = c - len * 60000;
            return FitSchema.stoppageSec(d > 0 ? d : 0);
        }

        function checkStats(what as String) as Boolean {
            var ps = ctl.periodStats();
            var k = ctl.getPeriod();
            if (ps.size() != k) {
                return fail(what + ": periodStats size " + ps.size() + " != " + k);
            }
            var sum = 0;
            for (var i = 0; i < ps.size(); i++) {
                if (ps[i].period != i + 1) {
                    return fail(what + ": record " + i + " period " + ps[i].period);
                }
                sum += ps[i].playingMs;
            }
            var tot = ctl.totalPlayingMs();
            if (tot == null || tot != sum) {
                return fail(what + ": totalPlayingMs " + tot + " != sum " + sum);
            }
            if (sum != playMs) {
                return fail(what + ": sum " + sum + " != time in PLAYING " + playMs);
            }
            if (rec.timerMs() < sum) {
                return fail(what + ": timer " + rec.timerMs() + " < sum " + sum);
            }
            return true;
        }

        // Number of Periods is frozen after Extra time and in FULL_TIME /
        // SHOOTOUT (Req 11.8).
        function checkNumFrozen(what as String) as Boolean {
            if (ctl.applyNumPeriods(rng.intIn(1, 4))) {
                return fail(what + ": Number of Periods change accepted");
            }
            return true;
        }

        function playSteps() as Boolean {
            var steps = rng.next() % 5;
            for (var i = 0; i < steps; i++) {
                step++;
                var a = rng.next() % 6;
                if (a <= 2) {
                    var dt = 1000 * (rng.next() % 900);
                    if (ctl.getState() == MatchState.PLAYING) {
                        playMs += dt;
                    }
                    time.advance(dt);
                    ctl.tick();
                } else if (a == 3) {
                    ctl.onButton();   // pause toggle
                } else if (a == 4) {
                    ctl.onGoal(rng.bool());
                } else if (target == 0 || target == 1 || target == 3) {
                    ko = !ko;
                    ctl.applyKnockout(ko);
                }
                if (ctl.etPlayed() && !checkNumFrozen("play")) {
                    return false;
                }
            }
            return true;
        }

        function breakTicks() as Void {
            var steps = rng.next() % 3;
            for (var i = 0; i < steps; i++) {
                step++;
                time.advance(1000 * (rng.next() % 900));
                ctl.tick();
            }
        }

        // Save (or exit) and check the laps.
        function finish(save as Boolean, via as Number) as Boolean {
            var k = ctl.getPeriod();
            if (k < 1 || k > N + 2) {
                return fail("bad period at finish");
            }
            expStop[k - 1] = stopSec(k, ctl.clockMs());
            var addLaps = rec.count("addLap");
            if (save) {
                if (!ctl.onSaveChosen()) {
                    return fail("save failed");
                }
            } else {
                ctl.onAppExit();
            }
            endedVia = via;
            if (!rec.saved || ctl.getState() != MatchState.PRE_MATCH) {
                return fail("not saved");
            }
            if (rec.count("addLap") != addLaps || addLaps != k - 1) {
                return fail("addLap count " + rec.count("addLap") + " for k " + k);
            }
            var laps = rec.closedLaps;
            if (laps.size() != k) {
                return fail("laps " + laps.size() + " != k " + k);
            }
            for (var i = 0; i < k; i++) {
                if (laps[i][0] != i + 1 || laps[i][1] != expStop[i]) {
                    return fail("lap " + i + " = " + laps[i].toString() + ", want [" + (i + 1) + ", "
                        + expStop[i] + "]");
                }
            }
            if (rec.numPeriods != N) {
                return fail("num_periods " + rec.numPeriods);
            }
            return true;
        }

        function inPeriod() as Boolean {
            if (!playSteps()) {
                return false;
            }
            step++;
            if (target == 3 && rng.bool()) {
                if (ctl.getState() == MatchState.PLAYING) {
                    ctl.onButton();
                }
                ctl.onStopTapped();
                if (ctl.getState() != MatchState.SUMMARY) {
                    return fail("Stop");
                }
                return true;
            }
            var p = ctl.getPeriod();
            ctl.onEndHalfConfirmed();
            var st = ctl.getState();
            if (st != MatchState.HALFTIME && st != MatchState.FULL_TIME
                    && st != MatchState.SUMMARY) {
                return fail("End half");
            }
            if (ctl.getPeriod() != p || ctl.periodStats().size() != p) {
                return fail("End half changed period or stats");
            }
            expStop[p - 1] = stopSec(p, ctl.clockMs());
            return true;
        }

        function fullTime() as Boolean {
            if (!checkNumFrozen("fullTime")) {
                return false;
            }
            var et = ctl.offersExtraTime();
            if (target == 4 && (!et || rng.bool())) {
                return finish(false, 4);
            }
            if (et && rng.bool()) {
                ctl.onExtraTimeChosen();
                sawEt = true;
                return ctl.getState() == MatchState.HALFTIME ? true : fail("Extra time");
            }
            if (target == 2 || target == 5 || (target != 0 && rng.bool())) {
                ctl.onPenaltiesChosen();
                return ctl.getState() == MatchState.SHOOTOUT ? true : fail("Penalties");
            }
            ctl.onEndMatchConfirmed();
            return ctl.getState() == MatchState.SUMMARY ? true : fail("End match");
        }

        function shootout() as Boolean {
            var addLaps = rec.count("addLap");
            var nLaps = rec.closedLaps.size();
            var kicks = rng.next() % 12;
            for (var i = 0; i < kicks; i++) {
                step++;
                if (rng.next() % 5 == 0) {
                    ctl.onUndoKick();
                } else {
                    ctl.onKick(rng.bool(), rng.bool());
                }
            }
            if (!checkNumFrozen("shootout")) {
                return false;
            }
            if (rec.count("addLap") != addLaps || rec.closedLaps.size() != nLaps) {
                return fail("Shootout added a lap");
            }
            if (target == 5) {
                return finish(false, 5);
            }
            ctl.onEndShootoutConfirmed();
            return ctl.getState() == MatchState.SUMMARY ? true : fail("End shootout");
        }

        function summary() as Boolean {
            if (!checkStats("summary")) {
                return false;
            }
            ctl.onSummaryDone();
            if (ctl.getState() != MatchState.SAVE_MENU || !checkStats("saveMenu")) {
                return fail("SAVE_MENU");
            }
            if (resumes < wantResumes) {
                resumes++;
                ctl.onResumeChosen();
                return true;
            }
            var r = ctl.endReason();
            var via = r == MatchState.FINISHED ? 0
                : r == MatchState.ENDED_AT_HALFTIME ? 1
                : r == MatchState.ENDED_AT_SHOOTOUT ? 2 : 3;
            return finish(true, via);
        }

        function run() as Boolean {
            for (var i = 0; i < MAX_STEPS; i++) {
                step++;
                if (rec.numPeriods != null && rec.numPeriods != N) {
                    return fail("num_periods " + rec.numPeriods);
                }
                var st = ctl.getState();
                var ok = true;
                if (st == MatchState.PRE_MATCH || st == MatchState.HALFTIME) {
                    if (st == MatchState.PRE_MATCH && endedVia >= 0) {
                        return true;
                    }
                    if (st == MatchState.HALFTIME) {
                        if (ctl.etPlayed() && !checkNumFrozen("halftime")) {
                            return false;
                        }
                        breakTicks();
                        if (target == 1 && rng.bool()) {
                            ctl.onEndMatchConfirmed();
                            continue;
                        }
                    }
                    var laps = rec.closedLaps.size();
                    var p = ctl.getPeriod();
                    ctl.onButton();   // kickoff
                    if (ctl.getState() != MatchState.PLAYING || ctl.getPeriod() != p + 1
                            || rec.closedLaps.size() != (p == 0 ? 0 : laps + 1)) {
                        return fail("kickoff");
                    }
                    ok = inPeriod();
                } else if (st == MatchState.PLAYING || st == MatchState.PAUSED) {
                    ok = inPeriod();   // after a Resume
                } else if (st == MatchState.FULL_TIME) {
                    ok = fullTime();
                } else if (st == MatchState.SHOOTOUT) {
                    ok = shootout();
                } else if (st == MatchState.SUMMARY) {
                    ok = summary();
                } else {
                    return fail("unexpected state");
                }
                if (!ok) {
                    return false;
                }
            }
            return fail("loop ended without Save or exit");
        }
    }

    // Runs seeds [from, to) and checks that every end path, Extra time and a
    // Resume were reached.
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        var cov = [false, false, false, false, false, false, false, false] as Array<Boolean>;
        for (var i = from; i < to; i++) {
            var r = new LpRun(SEED_BASE + i, logger, i % 6);
            if (!r.run()) {
                ok = false;
            }
            if (r.endedVia >= 0) {
                cov[r.endedVia] = true;
            }
            cov[6] = cov[6] || r.sawEt;
            cov[7] = cov[7] || r.resumes > 0;
        }
        for (var j = 0; j < cov.size(); j++) {
            if (!cov[j]) {
                logger.error("seeds " + from + ".." + to + " coverage gap " + j);
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    (:test)
    function lapsA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 50);
    }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    (:test)
    function lapsB(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 100);
    }

    // Feature: extra-time-and-penalties, Property 11: One lap and one Period record per Period played
    // Example: 2 x 45 + 2 x 15 with a 30-Kick Shootout (15 home, 15 away) ->
    // 4 laps [1, 2, 3, 4], ET stoppage against 15 minutes, num_periods 2.
    (:test)
    function lapsExample(logger as Test.Logger) as Boolean {
        var time = new FakeTime(1000);
        var rec = new FakeRecorder(time);
        var settings = new SettingsModel(new MemoryStore());
        settings.load();
        var ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(),
            time, settings);
        ctl.applyHalfLength(45);
        ctl.applyEtLength(15);
        ctl.applyKnockout(true);
        // Match Clock at End half for each Period (ms).
        var ends = [47 * 60000, 48 * 60000, 16 * 60000, 17 * 60000 + 30000] as Array<Number>;
        for (var p = 0; p < 4; p++) {
            ctl.onButton();   // kickoff
            time.advance(ends[p]);
            ctl.tick();
            ctl.onEndHalfConfirmed();
            if (p == 1) {
                if (ctl.getState() != MatchState.FULL_TIME) {
                    logger.error("no FULL_TIME after 2nd half");
                    return false;
                }
                ctl.onExtraTimeChosen();
            }
            if (p < 3) {
                time.advance(5 * 60000);   // Break
                ctl.tick();
            }
        }
        if (ctl.getState() != MatchState.FULL_TIME) {
            logger.error("no FULL_TIME after 2nd ET half");
            return false;
        }
        ctl.onPenaltiesChosen();
        for (var i = 0; i < 15; i++) {
            ctl.onKick(true, i % 3 != 0);    // 10 scored
            ctl.onKick(false, i % 2 == 0);   // 8 scored
        }
        var sh = ctl.shootout();
        if (sh == null || sh.kicks(true) != 15 || sh.kicks(false) != 15) {
            logger.error("Shootout kicks");
            return false;
        }
        if (rec.count("addLap") != 3) {
            logger.error("addLap before save " + rec.count("addLap"));
            return false;
        }
        ctl.onEndShootoutConfirmed();
        if (ctl.periodStats().size() != 4) {
            logger.error("periodStats " + ctl.periodStats().size());
            return false;
        }
        ctl.onSummaryDone();
        if (ctl.periodStats().size() != 4 || !ctl.onSaveChosen()) {
            logger.error("save");
            return false;
        }
        var want = [[1, 120], [2, 180], [3, 60], [4, 150]] as Array<Array<Number>>;
        var laps = rec.closedLaps;
        var ok = laps.size() == 4;
        for (var j = 0; ok && j < 4; j++) {
            ok = laps[j][0] == want[j][0] && laps[j][1] == want[j][1];
        }
        if (!ok) {
            logger.error("laps " + laps.toString());
            return false;
        }
        if (rec.numPeriods != 2 || rec.etLen != 15 || rec.penHome != 10 || rec.penAway != 8) {
            logger.error("fields " + rec.numPeriods + " " + rec.etLen + " " + rec.penHome
                + " " + rec.penAway);
            return false;
        }
        return true;
    }
}
