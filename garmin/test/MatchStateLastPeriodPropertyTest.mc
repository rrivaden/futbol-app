// Feature: match-clock-and-labels-fix, Property 1: Full time in the last
// regulation half (C3)
//
// MatchState.isLastPeriod(p, n) is true exactly when p == n (it delegates to
// Periods.isLastRegulation; the controller keeps p <= n). For any
// controller reached through a random sequence of intents,
// MatchController.isLastPeriod() equals MatchState.isLastPeriod(getPeriod(),
// numPeriods()) at every step, and End Half enters SUMMARY(FINISHED) exactly
// when it is true, HALFTIME otherwise. The UI picks "FULL TIME" / "Full
// time?" from the same decision (Toast, HalfPromptDelegate; tour shots).
// **Validates: Requirements 2.4, 2.5, 3.1, 3.2**
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed replays with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchStateLastPeriodPropertyTests {
    (:test)
    class LpRig {
        var time as FakeTime;
        var ctl as MatchController;
        function initialize(numPeriods as Number, halfLen as Number) {
            time = new FakeTime(1000);
            var rec = new FakeRecorder(time);
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(), time, settings);
            ctl.applyNumPeriods(numPeriods);
            ctl.applyHalfLength(halfLen);
        }
        function wait(ms as Number) as Void {
            time.advance(ms);
            ctl.tick();
        }
    }

    (:test)
    module LpProp {
        const ITERATIONS_PER_TEST = 40;
        const STEPS = 30;
        const SEED = 29000;

        function fail(logger as Test.Logger, seed as Number, log as String, msg as String) as Boolean {
            logger.error("Property 1 failed: seed " + seed + " [" + log + "]: " + msg);
            return false;
        }

        // isLastPeriod() agrees with the pure function.
        function agrees(r as LpRig) as Boolean {
            var c = r.ctl;
            return c.isLastPeriod() == MatchState.isLastPeriod(c.getPeriod(), c.numPeriods());
        }

        // End Half from Playing or Paused; checks the outcome against the
        // decision read just before. Returns an error or null.
        function endHalf(r as LpRig, counts as Array<Number>) as String? {
            var c = r.ctl;
            var last = c.isLastPeriod();
            var p = c.getPeriod();
            c.onEndHalfConfirmed();
            if (last) {
                counts[1] = counts[1] + 1;
                if (c.getState() != MatchState.SUMMARY || c.endReason() != MatchState.FINISHED) {
                    return "last Period " + p + "/" + c.numPeriods() + ": End Half gave state "
                        + c.getState() + " reason " + c.endReason() + ", expected SUMMARY/FINISHED";
                }
            } else {
                counts[0] = counts[0] + 1;
                if (c.getState() != MatchState.HALFTIME || c.getPeriod() != p) {
                    return "Period " + p + "/" + c.numPeriods() + ": End Half gave state "
                        + c.getState() + ", expected HALFTIME";
                }
            }
            return null;
        }

        // Runs iterations [from, from + count): random waits, pause/resume,
        // goals, Number of Periods changes (min .. 4), End Half and kickoffs,
        // until the Match ends in Summary or the steps run out.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            var counts = [0, 0, 0] as Array<Number>;   // halftime, finished, numPeriods changes
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new LpRig(rng.intIn(1, 4), rng.intIn(1, 5));
                var c = r.ctl;
                var log = "np " + c.numPeriods();
                if (!agrees(r)) {
                    return fail(logger, seed, log, "PreMatch isLastPeriod " + c.isLastPeriod());
                }
                c.onButton();   // kickoff
                log += " kickoff";
                for (var s = 0; s < STEPS && c.getState() != MatchState.SUMMARY; s++) {
                    var st = c.getState();
                    var k = rng.intIn(0, 5);
                    if (st == MatchState.HALFTIME) {
                        if (k < 2) {
                            var v = rng.intIn(c.minNumPeriods(), 4);
                            c.applyNumPeriods(v);
                            counts[2] = counts[2] + 1;
                            log += " np" + v;
                        } else {
                            c.onButton();
                            log += " kickoff";
                        }
                    } else if (k == 0) {
                        var ms = rng.intIn(0, 120000);
                        r.wait(ms);
                        log += " w" + ms;
                    } else if (k == 1) {
                        c.onButton();
                        log += st == MatchState.PLAYING ? " pause" : " resume";
                    } else if (k == 2) {
                        c.onGoal(rng.bool());
                        log += " goal";
                    } else if (k == 3) {
                        var v = rng.intIn(c.minNumPeriods(), 4);
                        c.applyNumPeriods(v);
                        counts[2] = counts[2] + 1;
                        log += " np" + v;
                    } else {
                        log += " endHalf@" + c.getPeriod() + "/" + c.numPeriods();
                        var err = endHalf(r, counts);
                        if (err != null) {
                            return fail(logger, seed, log, err);
                        }
                    }
                    if (!agrees(r)) {
                        return fail(logger, seed, log, "state " + c.getState() + " Period " + c.getPeriod()
                            + "/" + c.numPeriods() + " isLastPeriod " + c.isLastPeriod());
                    }
                }
            }
            if (counts[0] == 0 || counts[1] == 0 || counts[2] == 0) {
                logger.error("Property 1: vacuous run in seeds " + (SEED + from) + ".." + (SEED + from + count - 1)
                    + " (halftime " + counts[0] + ", finished " + counts[1] + ", np changes " + counts[2] + ")");
                return false;
            }
            return true;
        }
    }

    // Pure function table.
    (:test)
    function lastPeriodTable(logger as Test.Logger) as Boolean {
        // [period, numPeriods, expected (1 true, 0 false)]
        var cases = [[1, 2, 0], [2, 2, 1], [2, 3, 0], [3, 3, 1], [3, 2, 0], [1, 1, 1]] as Array<Array<Number>>;
        var ok = true;
        for (var i = 0; i < cases.size(); i++) {
            var got = MatchState.isLastPeriod(cases[i][0], cases[i][1]);
            if (got != (cases[i][2] == 1)) {
                logger.error("Property 1 failed: isLastPeriod(" + cases[i][0] + ", " + cases[i][1] + ") = " + got);
                ok = false;
            }
        }
        return ok;
    }

    // Number of Periods raised from 2 to 3 during Period 2: the decision
    // flips to false and End Half goes to Halftime; Period 3 is then last.
    (:test)
    function lastPeriodRaisedMidMatch(logger as Test.Logger) as Boolean {
        var r = new LpRig(2, 1);
        var c = r.ctl;
        var ok = true;
        c.onButton();               // Period 1
        if (c.isLastPeriod()) {
            logger.error("Period 1 of 2 reported last");
            ok = false;
        }
        c.onEndHalfConfirmed();     // Halftime
        c.onButton();               // Period 2
        if (!c.isLastPeriod()) {
            logger.error("Period 2 of 2 not reported last");
            ok = false;
        }
        c.applyNumPeriods(3);
        if (c.isLastPeriod()) {
            logger.error("Period 2 of 3 reported last after raising Number of Periods");
            ok = false;
        }
        c.onEndHalfConfirmed();
        if (c.getState() != MatchState.HALFTIME) {
            logger.error("End Half in Period 2 of 3 gave state " + c.getState() + ", expected HALFTIME");
            ok = false;
        }
        c.onButton();               // Period 3
        if (!c.isLastPeriod()) {
            logger.error("Period 3 of 3 not reported last");
            ok = false;
        }
        c.onEndHalfConfirmed();
        if (c.getState() != MatchState.SUMMARY || c.endReason() != MatchState.FINISHED) {
            logger.error("End Half in Period 3 of 3 gave state " + c.getState() + " reason " + c.endReason());
            ok = false;
        }
        return ok;
    }

    (:test)
    function lastPeriodSeeds0(logger as Test.Logger) as Boolean {
        return LpProp.run(logger, 0, LpProp.ITERATIONS_PER_TEST);
    }

    (:test)
    function lastPeriodSeeds1(logger as Test.Logger) as Boolean {
        return LpProp.run(logger, LpProp.ITERATIONS_PER_TEST, LpProp.ITERATIONS_PER_TEST);
    }
}
