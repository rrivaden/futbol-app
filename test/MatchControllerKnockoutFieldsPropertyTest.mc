import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerKnockoutFieldsPropertyTests {
    // Property 12 (extra-time-and-penalties task 5.10; Req 8.2, 8.3, 8.4, 8.5,
    // 8.6, 10.3, 11.2). One iteration: a Match with random Knockout and score
    // settings at kickoff, random later Knockout and score toggles, random ET
    // Length changes, Extra time or not, a Shootout or not, 0..2 Resume round
    // trips, and Save or app exit. Checks after every step and at Save / exit:
    //   - createdFields.knockoutFields equals Knockout At Kickoff;
    //   - with Knockout off at kickoff, setKnockoutFields is never called;
    //   - with Knockout on, the last values written equal
    //     (Extra time ? ET Length : 0, Shootout ? home : 255, Shootout ? away : 255),
    //     whatever the score setting.
    const SEED_BASE = 61000;
    const MAX_STEPS = 80;

    (:test)
    class KfRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var ko as Boolean;
        var scoreOn as Boolean;
        var etLen as Number;
        var halfLen as Number;
        var koAtKick as Boolean = false;
        var kicked as Boolean = false;
        var sawEt as Boolean = false;
        var sawShootout as Boolean = false;
        // setKnockoutFields count when Penalties was chosen.
        var penPushes as Number = 0;
        var resumes as Number = 0;
        var wantResumes as Number;
        // 0 = Save, 1 = app exit, -1 until done.
        var endedVia as Number = -1;

        function initialize(s as Number, lg as Test.Logger) {
            seed = s;
            logger = lg;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(),
                time, settings);
            halfLen = rng.intIn(1, 45);
            ctl.applyHalfLength(halfLen);
            etLen = rng.intIn(1, halfLen);   // ET Length is 1..Half Length
            ctl.applyEtLength(etLen);
            scoreOn = rng.bool();
            ctl.applyScoreEnabled(scoreOn);
            ko = rng.next() % 4 != 0;
            ctl.applyKnockout(ko);
            wantResumes = rng.next() % 3;
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " step " + step + " state " + ctl.getState()
                + " period " + ctl.getPeriod() + " koAtKick " + koAtKick + ": " + msg);
            return false;
        }

        // Reference values: [et_length, pen_home, pen_away]. Null on a
        // Shootout that the controller lost.
        // atEnd: the values due at Save or exit, which always push.
        function ref(atEnd as Boolean) as Array<Number>? {
            var sh = ctl.shootout();
            if (sawShootout && sh == null) {
                return null;
            }
            // Entering the Shootout makes no recorder call (Req 5.9), so the
            // pen fields stay 255 until the next knockout push.
            if (!atEnd && sh != null && rec.count("setKnockoutFields") <= penPushes) {
                sh = null;
            }
            return [sawEt ? etLen : 0, sh != null ? sh.score(true) : 255,
                sh != null ? sh.score(false) : 255] as Array<Number>;
        }

        function checkAgainst(r as Array<Number>?, what as String) as Boolean {
            if (!kicked) {
                if (rec.count("setKnockoutFields") != 0) {
                    return fail(what + ": setKnockoutFields before kickoff");
                }
                return true;
            }
            var cf = rec.createdFields;
            if (cf == null || cf.knockoutFields != koAtKick) {
                return fail(what + ": createdFields.knockoutFields");
            }
            var n = rec.count("setKnockoutFields");
            if (!koAtKick) {
                if (n != 0) {
                    return fail(what + ": " + n + " setKnockoutFields calls with Knockout off");
                }
                return true;
            }
            if (r == null) {
                return fail(what + ": Shootout lost");
            }
            if (n == 0 || rec.etLen != r[0] || rec.penHome != r[1] || rec.penAway != r[2]) {
                return fail(what + ": calls " + n + " fields (" + rec.etLen + ", " + rec.penHome
                    + ", " + rec.penAway + ") want " + r.toString());
            }
            return true;
        }

        function check(what as String) as Boolean {
            return checkAgainst(ref(false), what);
        }

        // One random side step: time, ET Length, Knockout or score toggles.
        function sideStep() as Boolean {
            step++;
            var a = rng.next() % 8;
            if (a <= 2) {
                time.advance(1000 * (rng.next() % 900));
                ctl.tick();
            } else if (a <= 4) {
                var v = rng.intIn(1, halfLen);
                if (ctl.applyEtLength(v)) {
                    etLen = v;
                }
            } else if (a == 5) {
                ko = !ko;
                ctl.applyKnockout(ko);
            } else if (a == 6) {
                scoreOn = !scoreOn;
                ctl.applyScoreEnabled(scoreOn);
            } else {
                ctl.onGoal(rng.bool());
            }
            return check("side");
        }

        function sideSteps(max as Number) as Boolean {
            var steps = rng.next() % max;
            for (var i = 0; i < steps; i++) {
                if (!sideStep()) {
                    return false;
                }
            }
            return true;
        }

        function finish(save as Boolean) as Boolean {
            step++;
            var r = ref(true);
            if (save) {
                if (!ctl.onSaveChosen()) {
                    return fail("save failed");
                }
            } else {
                ctl.onAppExit();
            }
            endedVia = save ? 0 : 1;
            if (!rec.saved || ctl.getState() != MatchState.PRE_MATCH) {
                return fail("not saved");
            }
            return checkAgainst(r, save ? "save" : "exit");
        }

        function inPeriod() as Boolean {
            var steps = rng.next() % 5;
            for (var i = 0; i < steps; i++) {
                if (rng.next() % 4 == 0) {
                    step++;
                    ctl.onButton();   // pause toggle
                    if (!check("pause")) {
                        return false;
                    }
                } else if (!sideStep()) {
                    return false;
                }
            }
            step++;
            if (rng.next() % 12 == 0) {
                return finish(false);
            }
            if (rng.next() % 10 == 0) {
                if (ctl.getState() == MatchState.PLAYING) {
                    ctl.onButton();
                }
                ctl.onStopTapped();
                return check("stop");
            }
            ctl.onEndHalfConfirmed();
            return check("end half");
        }

        function fullTime() as Boolean {
            if (!sideSteps(3)) {
                return false;
            }
            step++;
            var c = rng.next() % 6;
            if (c == 0) {
                return finish(false);
            }
            if (ctl.offersExtraTime() && c <= 2) {
                ctl.onExtraTimeChosen();
                if (ctl.getState() != MatchState.HALFTIME) {
                    return fail("Extra time");
                }
                sawEt = true;
                return check("extra time");
            }
            if (c <= 4) {
                var nCalls = rec.calls.size();
                penPushes = rec.count("setKnockoutFields");
                ctl.onPenaltiesChosen();
                if (ctl.getState() != MatchState.SHOOTOUT) {
                    return fail("Penalties");
                }
                if (rec.calls.size() != nCalls) {
                    return fail("Penalties made a recorder call");
                }
                sawShootout = true;
                return check("penalties");
            }
            ctl.onEndMatchConfirmed();
            return check("end match");
        }

        function shootout() as Boolean {
            var kicks = rng.next() % 12;
            for (var i = 0; i < kicks; i++) {
                if (rng.next() % 4 == 0) {
                    if (!sideStep()) {
                        return false;
                    }
                }
                step++;
                if (rng.next() % 5 == 0) {
                    ctl.onUndoKick();
                } else {
                    ctl.onKick(rng.bool(), rng.bool());
                }
                if (!check("kick")) {
                    return false;
                }
            }
            if (rng.next() % 5 == 0) {
                return finish(false);
            }
            step++;
            ctl.onEndShootoutConfirmed();
            return check("end shootout");
        }

        function summary() as Boolean {
            step++;
            ctl.onSummaryDone();
            if (ctl.getState() != MatchState.SAVE_MENU) {
                return fail("SAVE_MENU");
            }
            if (!sideSteps(3)) {
                return false;
            }
            if (resumes < wantResumes) {
                resumes++;
                step++;
                ctl.onResumeChosen();
                return check("resume");
            }
            return finish(true);
        }

        function run() as Boolean {
            for (var i = 0; i < MAX_STEPS; i++) {
                step++;
                var st = ctl.getState();
                var ok = true;
                if (st == MatchState.PRE_MATCH) {
                    if (endedVia >= 0) {
                        return true;
                    }
                    if (!sideSteps(3)) {
                        return false;
                    }
                    koAtKick = ko;
                    kicked = true;
                    step++;
                    ctl.onButton();   // kickoff
                    if (ctl.getState() != MatchState.PLAYING || !check("kickoff")) {
                        return fail("kickoff");
                    }
                    ok = inPeriod();
                } else if (st == MatchState.HALFTIME) {
                    if (!sideSteps(3)) {
                        return false;
                    }
                    step++;
                    if (rng.next() % 8 == 0) {
                        ctl.onEndMatchConfirmed();
                        ok = check("end at halftime");
                    } else {
                        ctl.onButton();   // kickoff
                        if (ctl.getState() != MatchState.PLAYING) {
                            return fail("kickoff");
                        }
                        ok = check("kickoff") && inPeriod();
                    }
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

    // Runs seeds [from, to) and checks coverage: Knockout off at kickoff, a
    // Knockout-on Shootout, Knockout-on Extra time, Save and app exit.
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        var cov = [false, false, false, false, false] as Array<Boolean>;
        for (var i = from; i < to; i++) {
            var r = new KfRun(SEED_BASE + i, logger);
            if (!r.run()) {
                ok = false;
            }
            cov[0] = cov[0] || !r.koAtKick;
            cov[1] = cov[1] || (r.koAtKick && r.sawShootout);
            cov[2] = cov[2] || (r.koAtKick && r.sawEt);
            if (r.endedVia >= 0) {
                cov[3 + r.endedVia] = true;
            }
        }
        for (var j = 0; j < cov.size(); j++) {
            if (!cov[j]) {
                logger.error("seeds " + from + ".." + to + " coverage gap " + j);
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 12: Knockout fields follow Knockout At Kickoff
    (:test)
    function knockoutFieldsA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 50);
    }

    // Feature: extra-time-and-penalties, Property 12: Knockout fields follow Knockout At Kickoff
    (:test)
    function knockoutFieldsB(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 100);
    }

    function newCtl(rec as FakeRecorder, time as FakeTime) as MatchController {
        var settings = new SettingsModel(new MemoryStore());
        settings.load();
        return new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(),
            time, settings);
    }

    // Plays one Period to End half at 10 minutes and, unless it was the last,
    // a 2-minute Break.
    function playHalf(ctl as MatchController, time as FakeTime) as Void {
        ctl.onButton();   // kickoff
        time.advance(10 * 60000);
        ctl.tick();
        ctl.onEndHalfConfirmed();
        time.advance(2 * 60000);
        ctl.tick();
    }

    // Feature: extra-time-and-penalties, Property 12: Knockout fields follow Knockout At Kickoff
    // Examples: Knockout on, no ET, no Shootout -> (0, 255, 255); a 0-0
    // Shootout after Extra time -> (et, 0, 0); Knockout turned on after
    // kickoff -> no setKnockoutFields call.
    (:test)
    function knockoutFieldsExamples(logger as Test.Logger) as Boolean {
        // (0, 255, 255)
        var time = new FakeTime(1000);
        var rec = new FakeRecorder(time);
        var ctl = newCtl(rec, time);
        ctl.applyHalfLength(10);
        ctl.applyKnockout(true);
        playHalf(ctl, time);
        playHalf(ctl, time);
        if (ctl.getState() != MatchState.FULL_TIME) {
            logger.error("ex1: no FULL_TIME");
            return false;
        }
        ctl.onEndMatchConfirmed();
        ctl.onSummaryDone();
        if (!ctl.onSaveChosen() || rec.etLen != 0 || rec.penHome != 255 || rec.penAway != 255) {
            logger.error("ex1: fields " + rec.etLen + " " + rec.penHome + " " + rec.penAway);
            return false;
        }

        // (et, 0, 0)
        time = new FakeTime(1000);
        rec = new FakeRecorder(time);
        ctl = newCtl(rec, time);
        ctl.applyHalfLength(10);
        ctl.applyEtLength(8);
        ctl.applyKnockout(true);
        playHalf(ctl, time);
        playHalf(ctl, time);
        ctl.onExtraTimeChosen();
        playHalf(ctl, time);
        playHalf(ctl, time);
        if (ctl.getState() != MatchState.FULL_TIME) {
            logger.error("ex2: no FULL_TIME after ET");
            return false;
        }
        ctl.onPenaltiesChosen();
        ctl.onKick(true, false);
        ctl.onKick(false, false);
        ctl.onEndShootoutConfirmed();
        ctl.onSummaryDone();
        if (!ctl.onSaveChosen() || rec.etLen != 8 || rec.penHome != 0 || rec.penAway != 0) {
            logger.error("ex2: fields " + rec.etLen + " " + rec.penHome + " " + rec.penAway);
            return false;
        }

        // Knockout on after kickoff: no call, even through a Shootout.
        time = new FakeTime(1000);
        rec = new FakeRecorder(time);
        ctl = newCtl(rec, time);
        ctl.applyHalfLength(10);
        ctl.applyKnockout(false);
        ctl.onButton();   // kickoff
        ctl.applyKnockout(true);
        time.advance(10 * 60000);
        ctl.tick();
        ctl.onEndHalfConfirmed();
        playHalf(ctl, time);
        if (ctl.getState() == MatchState.FULL_TIME) {
            ctl.onPenaltiesChosen();
            ctl.onKick(true, true);
            ctl.onEndShootoutConfirmed();
        } else if (ctl.getState() == MatchState.PAUSED || ctl.getState() == MatchState.PLAYING) {
            logger.error("ex3: still playing");
            return false;
        }
        ctl.onSummaryDone();
        if (!ctl.onSaveChosen() || rec.createdFields == null
                || (rec.createdFields as FieldSpec).knockoutFields
                || rec.count("setKnockoutFields") != 0) {
            logger.error("ex3: setKnockoutFields calls " + rec.count("setKnockoutFields"));
            return false;
        }
        return true;
    }
}
