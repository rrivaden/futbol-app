import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerEndHalfOutcomePropertyTests {
    // Property 4 (extra-time-and-penalties task 5.4; Req 1.1, 1.2, 1.9, 1.10,
    // 1.11, 2.3, 10.1). One iteration: random Score tracking and Knockout at
    // kickoff, then each Period kicks off, takes a few random steps (clock,
    // pause toggle, goal), toggles Knockout at random and ends with End half.
    // The outcome is checked against the reference rule with Knockout as it is
    // at the moment of the call. After FULL_TIME at p == n, Extra time or End
    // match is chosen at random; the Match is played through to Summary.
    const SEED_BASE = 54000;
    const N = 2;   // default Number of Periods

    (:test)
    class EhRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var settings as SettingsModel;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var ko as Boolean;      // model Knockout
        var score as Boolean;   // Score tracking for this Match
        var sawEtOffer as Boolean = false;
        var sawP4FullTime as Boolean = false;
        // Example path: Knockout on at the End half of Period n and Extra
        // time chosen, so Period 4 FULL_TIME is reached.
        var forceEt as Boolean;

        function initialize(s as Number, lg as Test.Logger, force as Boolean) {
            forceEt = force;
            seed = s;
            logger = lg;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, new FakeAlerts(), time, settings);
            score = rng.next() % 2 == 0;
            ko = rng.next() % 2 == 0;
            ctl.applyScoreEnabled(score);
            ctl.applyKnockout(ko);
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " step " + step + " ko " + ko
                + " score " + score + ": " + msg);
            return false;
        }

        function toggleKo() as Boolean {
            if (rng.next() % 2 == 0) {
                ko = !ko;
                if (!ctl.applyKnockout(ko)) {
                    return fail("applyKnockout " + ko);
                }
            }
            return true;
        }

        function randomSteps() as Boolean {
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
                var st = ctl.getState();
                if (st != MatchState.PLAYING && st != MatchState.PAUSED) {
                    return fail("left Playing/Paused " + st);
                }
            }
            return true;
        }

        // Kick off Period p, play it, End half; returns the state reached
        // (checked against the reference), or null on failure.
        function playPeriod(p as Number) as MatchState.Id? {
            step++;
            if (rng.next() % 4 == 0 && !toggleKo()) {
                return null;
            }
            ctl.onButton();
            if (ctl.getState() != MatchState.PLAYING || ctl.getPeriod() != p) {
                fail("kickoff P" + p + " state " + ctl.getState() + " period " + ctl.getPeriod());
                return null;
            }
            if (!randomSteps() || !toggleKo()) {
                return null;
            }
            if (forceEt && p == N && !ko) {
                ko = true;
                ctl.applyKnockout(true);
            }
            step++;
            var laps = rec.count("addLap");
            var disables = gps.disableCalls;
            ctl.onEndHalfConfirmed();
            var want = MatchState.HALFTIME;   // p < n or p == n + 1
            if (p == N + 2 || (p == N && ko)) {
                want = MatchState.FULL_TIME;
            } else if (p == N) {
                want = MatchState.SUMMARY;
            }
            var st = ctl.getState();
            if (st != want) {
                fail("End half P" + p + " state " + st + " expected " + want);
                return null;
            }
            if (ctl.getPeriod() != p) {
                fail("period after End half " + ctl.getPeriod());
                return null;
            }
            if (rec.count("addLap") != laps) {
                fail("addLap at End half P" + p);
                return null;
            }
            if (st == MatchState.FULL_TIME) {
                if (gps.enabled || gps.disableCalls != disables + 1) {
                    fail("GPS in FULL_TIME " + gps.enabled + " " + gps.disableCalls);
                    return null;
                }
                // The Session timer runs through every Break.
                if (!rec.started) {
                    fail("Session timer stopped in FULL_TIME");
                    return null;
                }
                if (ctl.offersExtraTime() != (p == N)) {
                    fail("offersExtraTime " + ctl.offersExtraTime() + " at P" + p);
                    return null;
                }
                if (ctl.breakKind() != Periods.BREAK_FULL_TIME) {
                    fail("breakKind " + ctl.breakKind());
                    return null;
                }
            } else if (st == MatchState.SUMMARY && ctl.endReason() != MatchState.FINISHED) {
                fail("endReason " + ctl.endReason());
                return null;
            } else if (ctl.offersExtraTime()) {
                fail("offersExtraTime outside FULL_TIME");
                return null;
            }
            return st;
        }

        function endMatch() as Boolean {
            step++;
            ctl.onEndMatchConfirmed();
            if (ctl.getState() != MatchState.SUMMARY || ctl.endReason() != MatchState.FINISHED) {
                return fail("End match state " + ctl.getState() + " reason " + ctl.endReason());
            }
            return true;
        }

        function run() as Boolean {
            if (ctl.numPeriods() != N) {
                return fail("numPeriods " + ctl.numPeriods());
            }
            for (var p = 1; p <= N + 2; p++) {
                var st = playPeriod(p);
                if (st == null) {
                    return false;
                }
                if (st == MatchState.SUMMARY) {
                    return true;
                }
                if (st != MatchState.FULL_TIME) {
                    continue;   // HALFTIME: next kickoff
                }
                if (p == N + 2) {
                    sawP4FullTime = true;
                    step++;
                    ctl.onExtraTimeChosen();   // ignored after the 2nd ET Half
                    if (ctl.getState() != MatchState.FULL_TIME || ctl.getPeriod() != p) {
                        return fail("Extra time accepted after P" + p);
                    }
                    return endMatch();
                }
                sawEtOffer = true;
                if (rng.next() % 2 == 0 && !forceEt) {
                    return endMatch();
                }
                step++;
                ctl.onExtraTimeChosen();
                if (ctl.getState() != MatchState.HALFTIME || ctl.getPeriod() != p) {
                    return fail("Extra time not accepted after P" + p);
                }
            }
            return fail("loop ended without Summary");
        }
    }

    // Runs seeds [from, to); the first seed takes the forced Extra time path,
    // so the examples (Extra time offered after Period 2, refused after
    // Period 4) are reached in every range.
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        var etOffer = false;
        var p4 = false;
        for (var i = from; i < to; i++) {
            var r = new EhRun(SEED_BASE + i, logger, i == from);
            if (!r.run()) {
                ok = false;
            }
            etOffer = etOffer || r.sawEtOffer;
            p4 = p4 || r.sawP4FullTime;
        }
        if (!etOffer || !p4) {
            logger.error("seeds " + from + ".." + to + " coverage: etOffer " + etOffer + " p4 " + p4);
            ok = false;
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 4: End-half outcome
    (:test)
    function endHalfOutcomeA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 25);
    }

    // Feature: extra-time-and-penalties, Property 4: End-half outcome
    (:test)
    function endHalfOutcomeB(logger as Test.Logger) as Boolean {
        return runRange(logger, 25, 50);
    }

    // Feature: extra-time-and-penalties, Property 4: End-half outcome
    (:test)
    function endHalfOutcomeC(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 75);
    }

    // Feature: extra-time-and-penalties, Property 4: End-half outcome
    (:test)
    function endHalfOutcomeD(logger as Test.Logger) as Boolean {
        return runRange(logger, 75, 100);
    }
}
