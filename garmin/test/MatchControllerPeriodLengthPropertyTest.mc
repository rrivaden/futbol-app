import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerPeriodLengthPropertyTests {
    // Property 3 (extra-time-and-penalties task 5.2; Req 2.5, 2.6, 2.7, 2.9,
    // 3.6). One iteration: random Half Length (1..60) and ET Length
    // (1..Half Length; a lower Half Length lowers it), Knockout on, P1 -> Halftime -> P2 -> FULL_TIME -> Extra time -> ET1 ->
    // ET Halftime -> ET2 -> FULL_TIME, with at most 6 random steps plus one
    // forced crossing per Period (28 steps at most). Each step advances the
    // clock in whole seconds, toggles pause, or changes a length, then ticks
    // and checks the model.
    const SEED_BASE = 52000;
    const N = 2;   // default Number of Periods

    (:test)
    class PlRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var alerts as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var h as Number;              // model Half Length (min)
        var e as Number;              // model ET Length (min)
        var clock as Number = 0;      // model clock (ms) in this Period
        var fired as Boolean = false; // model alert latch for this Period
        var expAlerts as Number = 0;  // model end-of-half alert count
        var prevStopSec as Number = 0;

        function initialize(s as Number, lg as Test.Logger) {
            seed = s;
            logger = lg;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            alerts = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), alerts, time, settings);
            h = 1 + rng.next() % 60;
            e = 1 + rng.next() % h;   // ET Length is 1..Half Length
            ctl.applyHalfLength(h);
            ctl.applyEtLength(e);
            ctl.applyKnockout(true);
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " step " + step + " h " + h + " e " + e
                + " clock " + clock + ": " + msg);
            return false;
        }

        function lenMs(p as Number) as Number {
            return (p > N ? e : h) * 60000;
        }

        function advance(ms as Number) as Void {
            time.advance(ms);
            clock += ms;
        }

        // Advance to at least the Period Length plus 0..60 s.
        function crossAdvance(p as Number) as Void {
            var l = lenMs(p);
            advance((clock < l ? l - clock : 0) + 1000 * (rng.next() % 61));
        }

        function check(p as Number) as Boolean {
            var l = lenMs(p);
            if (ctl.getPeriod() != p) {
                return fail("period " + ctl.getPeriod());
            }
            if (ctl.periodLengthMin() * 60000 != l || ctl.periodLengthMs() != l) {
                return fail("periodLengthMin " + ctl.periodLengthMin());
            }
            if (ctl.clockMs() != clock) {
                return fail("clockMs " + ctl.clockMs());
            }
            var due = ctl.getState() == MatchState.PLAYING && clock >= l;
            if (ctl.endHalfDue() != due) {
                return fail("endHalfDue " + ctl.endHalfDue());
            }
            var stop = clock > l ? clock - l : 0;
            if (ctl.stoppageMs() != stop) {
                return fail("stoppageMs " + ctl.stoppageMs());
            }
            if (alerts.endOfHalfCount != expAlerts) {
                return fail("alerts " + alerts.endOfHalfCount + " expected " + expAlerts);
            }
            return true;
        }

        function tickModel(p as Number) as Boolean {
            var st = ctl.getState();
            ctl.tick();
            if (!fired && clock >= lenMs(p)) {
                fired = true;
                expAlerts++;
            }
            if (ctl.getState() != st) {
                return fail("tick changed state");
            }
            return check(p);
        }

        function randomStep(p as Number) as Boolean {
            var a = rng.next() % 10;
            if (a <= 5) {
                advance(1000 * (rng.next() % (lenMs(p) / 3000 + 1)));
            } else if (a == 6) {
                var want = ctl.getState() == MatchState.PLAYING ? MatchState.PAUSED : MatchState.PLAYING;
                ctl.onButton();
                if (ctl.getState() != want) {
                    return fail("pause toggle");
                }
            } else if (a == 7) {
                var v = 1 + rng.next() % h;
                if (!ctl.applyEtLength(v)) {
                    return fail("applyEtLength " + v);
                }
                e = v;
                if (p > N && v * 60000 > clock) {
                    fired = false;   // re-armed in an ET Half only
                }
            } else if (a == 8) {
                var v = 1 + rng.next() % 60;
                if (!ctl.applyHalfLength(v)) {
                    return fail("applyHalfLength " + v);
                }
                h = v;
                if (p <= N && v * 60000 > clock) {
                    fired = false;   // re-armed in a Regulation Period only
                }
                // A Half Length below the ET Length lowers the ET Length; in an
                // ET Half that re-arms the alert like applyEtLength.
                if (e > v) {
                    e = v;
                    if (p > N && v * 60000 > clock) {
                        fired = false;
                    }
                }
            } else {
                crossAdvance(p);
            }
            return tickModel(p);
        }

        function playPeriod(p as Number) as Boolean {
            ctl.onButton();
            clock = 0;
            fired = false;
            if (ctl.getState() != MatchState.PLAYING) {
                return fail("not PLAYING at start of P" + p);
            }
            if (p > 1) {
                var laps = rec.closedLaps;
                if (laps.size() != p - 1 || laps[p - 2][0] != p - 1 || laps[p - 2][1] != prevStopSec) {
                    return fail("closed laps " + laps);
                }
            }
            if (!check(p)) {
                return false;
            }
            var startAlerts = expAlerts;
            var steps = 1 + rng.next() % 6;
            for (var i = 0; i < steps; i++) {
                step++;
                if (!randomStep(p)) {
                    return false;
                }
            }
            if (expAlerts == startAlerts) {
                step++;
                crossAdvance(p);
                if (!tickModel(p)) {
                    return false;
                }
            }
            step++;
            var l = lenMs(p);
            prevStopSec = (clock > l ? clock - l : 0) / 1000;
            ctl.onEndHalfConfirmed();
            var want = (p == 1 || p == 3) ? MatchState.HALFTIME : MatchState.FULL_TIME;
            if (ctl.getState() != want) {
                return fail("state after End half P" + p + " " + ctl.getState());
            }
            if (rec.lapPeriod != p || rec.lapStoppageSec != prevStopSec) {
                return fail("lap fields " + rec.lapPeriod + "," + rec.lapStoppageSec
                    + " expected " + prevStopSec);
            }
            // No alert while the clock is stopped in the break.
            time.advance(5000);
            ctl.tick();
            if (alerts.endOfHalfCount != expAlerts) {
                return fail("alert in break");
            }
            return true;
        }

        function run() as Boolean {
            if (ctl.numPeriods() != N) {
                return fail("numPeriods " + ctl.numPeriods());
            }
            for (var p = 1; p <= 4; p++) {
                if (p == 3) {
                    ctl.onExtraTimeChosen();
                    if (ctl.getState() != MatchState.HALFTIME) {
                        return fail("Extra time not accepted");
                    }
                }
                if (!playPeriod(p)) {
                    return false;
                }
            }
            return true;
        }
    }

    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        for (var i = from; i < to; i++) {
            var r = new PlRun(SEED_BASE + i, logger);
            if (!r.run()) {
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    (:test)
    function periodLengthRulesClockA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 25);
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    (:test)
    function periodLengthRulesClockB(logger as Test.Logger) as Boolean {
        return runRange(logger, 25, 50);
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    (:test)
    function periodLengthRulesClockC(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 75);
    }

    // Feature: extra-time-and-penalties, Property 3: Period Length rules the clock logic
    (:test)
    function periodLengthRulesClockD(logger as Test.Logger) as Boolean {
        return runRange(logger, 75, 100);
    }

    function exCheck(logger as Test.Logger, label as String, cond as Boolean) as Boolean {
        if (!cond) {
            logger.error(label);
        }
        return cond;
    }
    // Half Length 20, ET Length 15, Knockout on, both Regulation Periods to
    // 20:00, Extra time, kickoff of the 1st ET Half. Returns the run.
    function etRun(logger as Test.Logger) as PlRun {
        var r = new PlRun(SEED_BASE, logger);
        r.ctl.applyHalfLength(20);
        r.ctl.applyEtLength(15);
        r.ctl.applyKnockout(true);
        for (var p = 1; p <= 2; p++) {
            r.ctl.onButton();
            r.time.advance(20 * 60000);
            r.ctl.tick();
            r.ctl.onEndHalfConfirmed();
        }
        r.ctl.onExtraTimeChosen();
        r.ctl.onButton();
        return r;
    }
    // Lowering the Half Length below the ET Length during an ET Half lowers the
    // Period Length at once and pushes et_length; the alert follows the
    // applyEtLength rule: a new length above the clock fires once when the
    // clock reaches it, a new length below the clock after the alert fired
    // does not fire again. Raising the Half Length leaves the ET Length.
    (:test)
    function halfLengthLowersEtLengthInEtHalf(logger as Test.Logger) as Boolean {
        var r = etRun(logger);
        var c = r.ctl;
        var ok = exCheck(logger, "not in ET1: state " + c.getState() + " period " + c.getPeriod(),
            c.getState() == MatchState.PLAYING && c.getPeriod() == 3);
        ok = exCheck(logger, "ET1 length " + c.periodLengthMin(), c.periodLengthMin() == 15) && ok;
        var alerts = r.alerts.endOfHalfCount;
        r.time.advance(5 * 60000);
        c.tick();
        var pushes = r.rec.count("setKnockoutFields");
        ok = exCheck(logger, "applyHalfLength(10) rejected", c.applyHalfLength(10)) && ok;
        ok = exCheck(logger, "etLength " + r.settings.etLength() + " != 10", r.settings.etLength() == 10) && ok;
        ok = exCheck(logger, "periodLengthMin " + c.periodLengthMin() + " != 10", c.periodLengthMin() == 10) && ok;
        ok = exCheck(logger, "et_length " + r.rec.etLen + " != 10 after the Half Length change",
            r.rec.etLen == 10 && r.rec.count("setKnockoutFields") == pushes + 1) && ok;
        ok = exCheck(logger, "alert before 10:00", r.alerts.endOfHalfCount == alerts) && ok;
        r.time.advance(5 * 60000);   // 10:00
        c.tick();
        ok = exCheck(logger, "no alert at the lowered length 10:00",
            r.alerts.endOfHalfCount == alerts + 1) && ok;
        ok = exCheck(logger, "endHalfDue false at 10:00", c.endHalfDue()) && ok;
        // Below the clock after the alert: Stoppage against 8:00, no new alert.
        ok = exCheck(logger, "applyHalfLength(8) rejected", c.applyHalfLength(8)) && ok;
        r.time.advance(1000);
        c.tick();
        ok = exCheck(logger, "alert fired again below the clock", r.alerts.endOfHalfCount == alerts + 1) && ok;
        ok = exCheck(logger, "periodLengthMin " + c.periodLengthMin() + " != 8", c.periodLengthMin() == 8) && ok;
        ok = exCheck(logger, "stoppageMs " + c.stoppageMs(), c.stoppageMs() == 2 * 60000 + 1000) && ok;
        ok = exCheck(logger, "et_length " + r.rec.etLen + " != 8", r.rec.etLen == 8) && ok;
        // Raising the Half Length: ET Length unchanged, no knockout push.
        pushes = r.rec.count("setKnockoutFields");
        ok = exCheck(logger, "applyHalfLength(30) rejected", c.applyHalfLength(30)) && ok;
        ok = exCheck(logger, "raise changed ET: " + c.periodLengthMin(),
            c.periodLengthMin() == 8 && r.settings.etLength() == 8) && ok;
        ok = exCheck(logger, "raise pushed knockout fields", r.rec.count("setKnockoutFields") == pushes) && ok;
        // A Half Length at or above the ET Length: no knockout push.
        ok = exCheck(logger, "applyHalfLength(8) rejected", c.applyHalfLength(8)) && ok;
        ok = exCheck(logger, "Half Length 8 pushed knockout fields", r.rec.count("setKnockoutFields") == pushes) && ok;
        return ok;
    }
    // Before the alert fired, a Half Length lowered below the clock in an ET
    // Half makes the next tick fire the alert once; the 2nd ET Half then uses
    // the lowered length too.
    (:test)
    function halfLengthBelowClockInEtHalf(logger as Test.Logger) as Boolean {
        var r = etRun(logger);
        var c = r.ctl;
        var alerts = r.alerts.endOfHalfCount;
        r.time.advance(3 * 60000);
        c.tick();
        var ok = exCheck(logger, "applyHalfLength(2) rejected", c.applyHalfLength(2));
        ok = exCheck(logger, "periodLengthMin " + c.periodLengthMin() + " != 2", c.periodLengthMin() == 2) && ok;
        c.tick();
        c.tick();
        ok = exCheck(logger, "alerts " + (r.alerts.endOfHalfCount - alerts) + " != 1",
            r.alerts.endOfHalfCount == alerts + 1) && ok;
        c.onEndHalfConfirmed();
        c.onButton();   // 2nd ET Half
        ok = exCheck(logger, "ET2 period " + c.getPeriod() + " length " + c.periodLengthMin(),
            c.getPeriod() == 4 && c.periodLengthMin() == 2) && ok;
        r.time.advance(2 * 60000);
        c.tick();
        ok = exCheck(logger, "no ET2 alert at 2:00", r.alerts.endOfHalfCount == alerts + 2) && ok;
        ok = exCheck(logger, "et_length " + r.rec.etLen + " != 2", r.rec.etLen == 2) && ok;
        return ok;
    }
    // In a Regulation Period, a Half Length below the ET Length lowers the ET
    // Length for later ET Halves; et_length stays 0 (no ET Half played yet)
    // and the Regulation alert rule is unchanged.
    (:test)
    function halfLengthLowersEtLengthInRegulation(logger as Test.Logger) as Boolean {
        var r = new PlRun(SEED_BASE, logger);
        var c = r.ctl;
        c.applyHalfLength(20);
        c.applyEtLength(15);
        c.applyKnockout(true);
        c.onButton();
        r.time.advance(5 * 60000);
        c.tick();
        var pushes = r.rec.count("setKnockoutFields");
        var ok = exCheck(logger, "applyHalfLength(10) rejected", c.applyHalfLength(10));
        ok = exCheck(logger, "P1 length " + c.periodLengthMin(), c.periodLengthMin() == 10) && ok;
        ok = exCheck(logger, "etLength " + r.settings.etLength(), r.settings.etLength() == 10) && ok;
        ok = exCheck(logger, "et_length " + r.rec.etLen + " pushes " + (r.rec.count("setKnockoutFields") - pushes),
            r.rec.etLen == 0 && r.rec.count("setKnockoutFields") == pushes + 1) && ok;
        ok = exCheck(logger, "half_length " + r.rec.halfLen, r.rec.halfLen == 10) && ok;
        r.time.advance(5 * 60000);
        c.tick();
        ok = exCheck(logger, "no P1 alert at 10:00", r.alerts.endOfHalfCount == 1) && ok;
        return ok;
    }
}
