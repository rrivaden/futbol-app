import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerShootoutPropertyTests {
    // Property 8 (extra-time-and-penalties task 5.6; Req 5.4, 5.10, 6.1, 6.3,
    // 6.7). One iteration: random Knockout at kickoff (Knockout is always on
    // at the End half of Period 2, so Penalties is offered), SHOOTOUT, then up
    // to 60 random Kick, Undo kick and lock toggle steps. A reference Shootout
    // is kept in step with every accepted Kick and undo; each step checks the
    // decided alert, decidedCount(), goalTick, the knockout field writes, the
    // lock and the state. Cap iterations start with 28 home Kicks so the
    // 30-Kick cap is reached.
    const SEED_BASE = 56000;
    const OPS = 60;
    const CAP_PREFILL = 28;

    (:test)
    class SoPropRun {
        var r as MatchControllerShootoutTests.SoRig;
        var ref as Shootout = new Shootout();
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var step as Number = 0;
        var ko as Boolean;          // Knockout at kickoff
        var capMode as Boolean;
        var locked as Boolean = false;
        var base as Number = 0;     // decidedCount() at SHOOTOUT
        var changes as Number = 0;  // undecided-to-decided steps so far
        var ticks as Number = 0;    // accepted Kicks so far
        var sawDecided as Boolean = false;
        var sawLockedKick as Boolean = false;
        var sawCap as Boolean = false;
        var sawUndo as Boolean = false;

        function initialize(s as Number, lg as Test.Logger, cap as Boolean) {
            seed = s;
            logger = lg;
            capMode = cap;
            rng = new Prng(s);
            ko = rnd(2) == 0;
            r = new MatchControllerShootoutTests.SoRig(ko);
        }

        // High bits of the LCG: its low bits have short periods.
        function rnd(k as Number) as Number {
            return (rng.next() >> 8) % k;
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " step " + step + " ko " + ko + " locked " + locked
                + " ref " + ref.score(true) + "/" + ref.kicks(true) + "-" + ref.score(false)
                + "/" + ref.kicks(false) + ": " + msg);
            return false;
        }

        function toShootout() as Boolean {
            r.playPeriod(60000);
            r.ctl.applyKnockout(true);
            r.playPeriod(60000);
            r.ctl.onPenaltiesChosen();
            if (r.ctl.getState() != MatchState.SHOOTOUT) {
                return fail("not SHOOTOUT: " + r.ctl.getState());
            }
            base = r.ctl.decidedCount();
            return true;
        }

        // op: 0 Kick, 1 Undo kick, 2 lock toggle.
        function doStep(op as Number, home as Boolean, scored as Boolean) as Boolean {
            step++;
            var c = r.ctl;
            var a = r.alr;
            var calls = r.rec.calls.size();
            var gpsCalls = r.gps.enableCalls + r.gps.disableCalls;
            var eoh = a.endOfHalfCount;
            var wasDecided = ref.isDecided();
            var accepted = false;
            if (op == 0) {
                c.onKick(home, scored);
                if (locked) {
                    sawLockedKick = true;
                } else {
                    accepted = ref.add(home, scored);
                    if (accepted) {
                        ticks++;
                    } else {
                        sawCap = true;
                    }
                }
            } else if (op == 1) {
                var got = c.onUndoKick();
                accepted = ref.undo();
                if (got != accepted) {
                    return fail("onUndoKick " + got);
                }
                sawUndo = sawUndo || accepted;
            } else {
                locked = !locked;
                c.setLocked(locked);
                if (c.isLocked() != locked) {
                    return fail("setLocked " + locked + " not accepted");
                }
            }
            if (accepted && !wasDecided && ref.isDecided()) {
                changes++;
                sawDecided = true;
            }

            if (c.getState() != MatchState.SHOOTOUT) {
                return fail("state " + c.getState());
            }
            var sh = c.shootout();
            if (sh == null) {
                return fail("no Shootout");
            }
            if (sh.kicks(true) != ref.kicks(true) || sh.kicks(false) != ref.kicks(false)
                    || sh.score(true) != ref.score(true) || sh.score(false) != ref.score(false)) {
                return fail("Shootout " + sh.score(true) + "/" + sh.kicks(true) + "-"
                    + sh.score(false) + "/" + sh.kicks(false));
            }
            if (sh.isDecided() != ref.isDecided()) {
                return fail("isDecided " + sh.isDecided());
            }
            if (a.shootoutDecidedCount != changes || c.decidedCount() != base + changes) {
                return fail("decided alerts " + a.shootoutDecidedCount + " count " + c.decidedCount()
                    + " expected " + changes + " / " + (base + changes));
            }
            if (a.goalTickCount != ticks) {
                return fail("goalTick " + a.goalTickCount + " expected " + ticks);
            }
            if (a.endOfHalfCount != eoh || r.gps.enableCalls + r.gps.disableCalls != gpsCalls) {
                return fail("endOfHalf or GPS call");
            }
            // Recorder: one setKnockoutFields per accepted Kick or undo when
            // Knockout was on at kickoff, nothing else.
            var want = calls + ((accepted && ko) ? 1 : 0);
            var now = r.rec.calls.size();
            if (now != want) {
                return fail("recorder calls " + (now - calls) + " op " + op + " accepted " + accepted);
            }
            if (accepted && ko) {
                if (!r.rec.calls[now - 1].equals("setKnockoutFields")
                        || r.rec.etLen != 0 || r.rec.penHome != ref.score(true)
                        || r.rec.penAway != ref.score(false)) {
                    return fail("knockout fields " + r.rec.calls[now - 1] + " " + r.rec.etLen
                        + "," + r.rec.penHome + "," + r.rec.penAway);
                }
            }
            return true;
        }

        function run() as Boolean {
            if (!toShootout()) {
                return false;
            }
            var randomOps = OPS;
            if (capMode) {
                for (var i = 0; i < CAP_PREFILL; i++) {
                    if (!doStep(0, true, rnd(2) == 0)) {
                        return false;
                    }
                }
                randomOps = OPS - CAP_PREFILL;
            }
            for (var i = 0; i < randomOps; i++) {
                var x = rnd(10);
                var op = x < 6 ? 0 : (x < 8 ? 1 : 2);
                // Cap iterations favour home Kicks so the 31st is tried.
                var home = capMode ? rnd(10) < 8 : rnd(2) == 0;
                if (!doStep(op, home, rnd(2) == 0)) {
                    return false;
                }
            }
            return true;
        }
    }

    // Runs seeds [from, to); every 4th seed is a cap iteration. Coverage:
    // a decided change, a locked Kick, a capped Kick and an accepted undo
    // are reached in every range.
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        var decided = false;
        var lockedKick = false;
        var cap = false;
        var undo = false;
        for (var i = from; i < to; i++) {
            var p = new SoPropRun(SEED_BASE + i, logger, i % 4 == 0);
            if (!p.run()) {
                ok = false;
            }
            decided = decided || p.sawDecided;
            lockedKick = lockedKick || p.sawLockedKick;
            cap = cap || p.sawCap;
            undo = undo || p.sawUndo;
        }
        if (!decided || !lockedKick || !cap || !undo) {
            logger.error("seeds " + from + ".." + to + " coverage: decided " + decided
                + " lockedKick " + lockedKick + " cap " + cap + " undo " + undo);
            ok = false;
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    (:test)
    function decidedBannerA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 25);
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    (:test)
    function decidedBannerB(logger as Test.Logger) as Boolean {
        return runRange(logger, 25, 50);
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    (:test)
    function decidedBannerC(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 75);
    }

    // Feature: extra-time-and-penalties, Property 8: Decided banner once per change
    (:test)
    function decidedBannerD(logger as Test.Logger) as Boolean {
        return runRange(logger, 75, 100);
    }
}
