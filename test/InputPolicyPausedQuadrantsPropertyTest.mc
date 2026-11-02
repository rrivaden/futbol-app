// Feature: match-clock-and-labels-fix, Property 4: Paused quadrant layout (C5)
//
// For any screen size w, h in [100, 500], page, scoreOn and unlocked Paused
// tap (x, y) with 0 <= x < w, 0 <= y < h:
//   (a) y >= h/2 (bottom half, any x): the action is END_HALF;
//   (b) y < h/2 and x >= w/2 (top-right quadrant): the action is STOP.
// Twin rigs: END_HALF from a Paused tap, confirmed, leaves the controller
// exactly as Match Menu End Half does (state, Period, end reason, recorder
// call log, GPS); declined, nothing changes; a top-right STOP tap gives the
// same result as onStopTapped().
// **Validates: Requirements 2.7, 2.9, 3.8**
//
// Bug condition exploration: unfixed InputPolicy.onTap returned STOP for
// every bottom-half tap and RESUME for every top-half tap (task 1). The
// assertions were tightened to == END_HALF / == STOP in task 3.1.
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed replays with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module InputPolicyPausedQuadrantsPropertyTests {
    (:test)
    module QuadProp {
        const ITERATIONS = 300;
        const SEED_BOTTOM = 22000;
        const SEED_TOP_RIGHT = 23000;
        function tap(page as Number, x as Number, y as Number, w as Number, h as Number,
                scoreOn as Boolean) as InputPolicy.Action {
            return InputPolicy.onTap(MatchState.PAUSED, false, page, x, y, w, h, scoreOn);
        }
        // y in [lo, hi], biased towards both ends.
        function coord(rng as Prng, lo as Number, hi as Number) as Number {
            var k = rng.intIn(0, 3);
            if (k == 0) {
                return lo;
            } else if (k == 1) {
                return hi;
            }
            return rng.intIn(lo, hi);
        }
        function desc(page as Number, x as Number, y as Number, w as Number, h as Number,
                scoreOn as Boolean) as String {
            return "onTap(PAUSED, false, " + page + ", " + x + ", " + y + ", " + w + ", " + h + ", "
                + scoreOn + ")";
        }

        // ---- Property 5 (preservation) --------------------------------------
        const SEED_TOP_LEFT = 25000;
        const SEED_LOCKED = 26000;
        const SEED_OTHER = 27000;
        const STATES = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
            MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU] as Array<MatchState.Id>;
        const NON_PAUSED = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.HALFTIME,
            MatchState.SUMMARY, MatchState.SAVE_MENU] as Array<MatchState.Id>;
        // Reference model of F's unlocked onTap outside PAUSED (design
        // "Input mapping"): goals on page 0 in PLAYING with score on, split at
        // w/2; DISMISS_REMINDER for any PRE_MATCH tap; NONE elsewhere.
        function refNonPaused(state as MatchState.Id, page as Number, x as Number, w as Number,
                scoreOn as Boolean) as InputPolicy.Action {
            if (state == MatchState.PLAYING) {
                if (scoreOn && page == 0) {
                    return (x < w / 2) ? InputPolicy.GOAL_HOME : InputPolicy.GOAL_AWAY;
                }
                return InputPolicy.NONE;
            }
            if (state == MatchState.PRE_MATCH) {
                return InputPolicy.DISMISS_REMINDER;
            }
            return InputPolicy.NONE;
        }

        // Boundary checks on one w x h screen (integer w/2, h/2).
        function checkBoundaries(logger as Test.Logger, w as Number, h as Number) as Boolean {
            var mx = w / 2;
            var my = h / 2;
            // [x, y, expected]
            var cases = [
                [mx - 1, my - 1, InputPolicy.RESUME],
                [mx, my - 1, InputPolicy.STOP],
                [0, my - 1, InputPolicy.RESUME],
                [w - 1, my - 1, InputPolicy.STOP],
                [0, my, InputPolicy.END_HALF],
                [mx - 1, my, InputPolicy.END_HALF],
                [mx, my, InputPolicy.END_HALF],
                [w - 1, my, InputPolicy.END_HALF]
            ] as Array<Array<Number>>;
            var ok = true;
            for (var i = 0; i < cases.size(); i++) {
                var c = cases[i];
                var a = tap(0, c[0], c[1], w, h, false);
                if (a != c[2]) {
                    logger.error("Property 4 failed: " + desc(0, c[0], c[1], w, h, false) + " returned "
                        + a + ", expected " + c[2]);
                    ok = false;
                }
            }
            return ok;
        }

        // ---- Twin rigs ------------------------------------------------------
        const TWIN_ITERATIONS = 40;
        const SEED_TWIN = 28000;

        (:test)
        class QRig {
            var time as FakeTime;
            var rec as FakeRecorder;
            var gps as FakeGps;
            var ctl as MatchController;
            function initialize(startMs as Number, numPeriods as Number, halfLen as Number) {
                time = new FakeTime(startMs);
                rec = new FakeRecorder(time);
                gps = new FakeGps();
                var settings = new SettingsModel(new MemoryStore());
                settings.load();
                ctl = new MatchController(rec, new FakeMetrics(rec), gps, new FakeAlerts(), time, settings);
                ctl.applyNumPeriods(numPeriods);
                ctl.applyHalfLength(halfLen);
            }
            function wait(ms as Number) as Void {
                time.advance(ms);
                ctl.tick();
            }
            // What MatchInputDelegate does with a Paused tap: END_HALF opens the
            // End Half confirmation; `confirm` is the user's answer.
            function pausedTap(x as Number, y as Number, w as Number, h as Number,
                    confirm as Boolean) as InputPolicy.Action {
                var a = InputPolicy.onTap(ctl.getState(), ctl.isLocked(), 0, x, y, w, h, ctl.scoreEnabled());
                if (a == InputPolicy.RESUME) {
                    ctl.onResumeTapped();
                } else if (a == InputPolicy.STOP) {
                    ctl.onStopTapped();
                } else if (a == InputPolicy.END_HALF && confirm) {
                    ctl.onEndHalfConfirmed();
                }
                return a;
            }
        }

        // Same random prefix on rigs (all fed identical ops); ends in PAUSED.
        function toPaused(rng as Prng, rigs as Array<QRig>) as Void {
            for (var i = 0; i < rigs.size(); i++) {
                rigs[i].ctl.onButton();   // kickoff
            }
            var n = rng.intIn(0, 6);
            for (var k = 0; k < n; k++) {
                var op = rng.intIn(0, 3);
                var ms = rng.intIn(0, 120000);
                var home = rng.bool();
                var hw = rng.intIn(0, 60000);
                for (var i = 0; i < rigs.size(); i++) {
                    var c = rigs[i].ctl;
                    if (op == 0) {
                        rigs[i].wait(ms);
                    } else if (op == 1) {
                        c.onGoal(home);
                    } else if (op == 2 && c.getState() == MatchState.PLAYING) {
                        c.onButton();
                        rigs[i].wait(ms);
                        c.onButton();
                    } else if (op == 3 && !c.isLastPeriod()) {
                        c.onEndHalfConfirmed();
                        rigs[i].wait(hw);
                        c.onButton();
                    }
                }
            }
            var pw = rng.intIn(0, 30000);
            for (var i = 0; i < rigs.size(); i++) {
                rigs[i].ctl.onButton();   // Paused
                rigs[i].wait(pw);
            }
        }

        function same(a as QRig, b as QRig) as String? {
            var ca = a.ctl;
            var cb = b.ctl;
            if (ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod()
                    || ca.endReason() != cb.endReason()) {
                return "state/period/reason " + ca.getState() + "/" + ca.getPeriod() + "/" + ca.endReason()
                    + " != " + cb.getState() + "/" + cb.getPeriod() + "/" + cb.endReason();
            }
            if (ca.clockMs() != cb.clockMs() || ca.summaryElapsedMs() != cb.summaryElapsedMs()) {
                return "clock/elapsed differ";
            }
            if (a.gps.enabled != b.gps.enabled || a.gps.enableCalls != b.gps.enableCalls
                    || a.gps.disableCalls != b.gps.disableCalls) {
                return "GPS differs";
            }
            var ra = a.rec.calls;
            var rb = b.rec.calls;
            if (ra.size() != rb.size()) {
                return "recorder log " + ra + " != " + rb;
            }
            for (var i = 0; i < ra.size(); i++) {
                if (!ra[i].equals(rb[i])) {
                    return "recorder call " + i + " " + ra[i] + " != " + rb[i];
                }
            }
            return null;
        }
    }

    // Concrete cases on 240x240: bottom half (60, 150) and (200, 200) are
    // END_HALF; top-right (180, 70) is STOP.
    (:test)
    function pausedQuadrantsConcrete(logger as Test.Logger) as Boolean {
        var ok = true;
        var pts = [[60, 150, InputPolicy.END_HALF], [200, 200, InputPolicy.END_HALF],
            [180, 70, InputPolicy.STOP]] as Array<Array<Number>>;
        for (var i = 0; i < pts.size(); i++) {
            var a = QuadProp.tap(0, pts[i][0], pts[i][1], 240, 240, false);
            if (a != pts[i][2]) {
                logger.error("Property 4 failed: " + QuadProp.desc(0, pts[i][0], pts[i][1], 240, 240, false)
                    + " returned " + a + ", expected " + pts[i][2]);
                ok = false;
            }
        }
        return ok;
    }

    // Boundaries at x = w/2 - 1, w/2 and y = h/2 - 1, h/2 on 240x240, 218x218
    // and odd / rectangular sizes.
    (:test)
    function pausedQuadrantBoundaries(logger as Test.Logger) as Boolean {
        var ok = true;
        var sizes = [[240, 240], [218, 218], [241, 241], [176, 280], [280, 176]] as Array<Array<Number>>;
        for (var i = 0; i < sizes.size(); i++) {
            ok = QuadProp.checkBoundaries(logger, sizes[i][0], sizes[i][1]) && ok;
        }
        return ok;
    }

    // Twin rigs: Paused END_HALF tap confirmed == Match Menu End Half;
    // declined == nothing; top-right STOP tap == onStopTapped().
    (:test)
    function pausedQuadrantTwinRigs(logger as Test.Logger) as Boolean {
        var counts = [0, 0] as Array<Number>;   // halftime, finished
        for (var it = 0; it < QuadProp.TWIN_ITERATIONS; it++) {
            var seed = QuadProp.SEED_TWIN + it;
            var rng = new Prng(seed);
            var t0 = rng.intIn(0, 100000);
            var np = rng.intIn(1, 4);
            var hl = rng.intIn(1, 5);
            var a = new QuadProp.QRig(t0, np, hl);   // Paused END_HALF tap, confirmed
            var b = new QuadProp.QRig(t0, np, hl);   // Match Menu End Half
            var c = new QuadProp.QRig(t0, np, hl);   // Paused END_HALF tap, declined
            var d = new QuadProp.QRig(t0, np, hl);   // untouched reference for c
            var e = new QuadProp.QRig(t0, np, hl);   // top-right STOP tap
            var f = new QuadProp.QRig(t0, np, hl);   // onStopTapped()
            QuadProp.toPaused(rng, [a, b, c, d, e, f] as Array<QuadProp.QRig>);
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var x = rng.intIn(0, w - 1);
            var y = rng.intIn(h / 2, h - 1);
            var tag = "seed " + seed + " (" + x + "," + y + ") " + w + "x" + h + " ";
            var act = a.pausedTap(x, y, w, h, true);
            b.ctl.onEndHalfConfirmed();
            if (act != InputPolicy.END_HALF) {
                logger.error("Property 4 failed: " + tag + "action " + act + ", expected END_HALF");
                return false;
            }
            var err = QuadProp.same(a, b);
            if (err != null) {
                logger.error("Property 4 failed: " + tag + "confirmed End half vs Match Menu: " + err);
                return false;
            }
            if (a.ctl.getState() == MatchState.HALFTIME) {
                counts[0] = counts[0] + 1;
            } else if (a.ctl.endReason() == MatchState.FINISHED) {
                counts[1] = counts[1] + 1;
            }
            c.pausedTap(x, y, w, h, false);
            err = QuadProp.same(c, d);
            if (err != null || c.ctl.getState() != MatchState.PAUSED) {
                logger.error("Property 4 failed: " + tag + "declined End half changed the controller: "
                    + err + " state " + c.ctl.getState());
                return false;
            }
            var sx = rng.intIn(w / 2, w - 1);
            var sy = rng.intIn(0, h / 2 - 1);
            act = e.pausedTap(sx, sy, w, h, true);
            f.ctl.onStopTapped();
            err = QuadProp.same(e, f);
            if (act != InputPolicy.STOP || err != null || e.ctl.endReason() != MatchState.STOPPED) {
                logger.error("Property 4 failed: seed " + seed + " top-right (" + sx + "," + sy + ") action "
                    + act + " vs onStopTapped: " + err + " reason " + e.ctl.endReason());
                return false;
            }
            // Time after the end: still identical (frozen Elapsed, clocks).
            var ms = rng.intIn(1, 60000);
            a.wait(ms);
            b.wait(ms);
            e.wait(ms);
            f.wait(ms);
            err = QuadProp.same(a, b);
            if (err == null) {
                err = QuadProp.same(e, f);
            }
            if (err != null) {
                logger.error("Property 4 failed: " + tag + "after " + ms + " ms: " + err);
                return false;
            }
        }
        if (counts[0] == 0 || counts[1] == 0) {
            logger.error("Property 4: vacuous twin run (halftime " + counts[0] + ", finished " + counts[1] + ")");
            return false;
        }
        return true;
    }

    // (a) Random bottom-half taps are END_HALF.
    (:test)
    function pausedBottomHalfNotStopProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < QuadProp.ITERATIONS; it++) {
            var seed = QuadProp.SEED_BOTTOM + it;
            var rng = new Prng(seed);
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = QuadProp.coord(rng, 0, w - 1);
            var y = QuadProp.coord(rng, h / 2, h - 1);
            var a = QuadProp.tap(page, x, y, w, h, scoreOn);
            if (a != InputPolicy.END_HALF) {
                logger.error("Property 4 failed: seed " + seed + ", " + QuadProp.desc(page, x, y, w, h, scoreOn)
                    + " returned " + a + ", expected END_HALF");
                return false;
            }
        }
        return true;
    }

    // (b) Random top-right taps are STOP.
    (:test)
    function pausedTopRightNotResumeProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < QuadProp.ITERATIONS; it++) {
            var seed = QuadProp.SEED_TOP_RIGHT + it;
            var rng = new Prng(seed);
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = QuadProp.coord(rng, w / 2, w - 1);
            var y = QuadProp.coord(rng, 0, h / 2 - 1);
            var a = QuadProp.tap(page, x, y, w, h, scoreOn);
            if (a != InputPolicy.STOP) {
                logger.error("Property 4 failed: seed " + seed + ", " + QuadProp.desc(page, x, y, w, h, scoreOn)
                    + " returned " + a + ", expected STOP");
                return false;
            }
        }
        return true;
    }

    // ---- Property 5: Preservation - Paused lock/back, top-left, other states --
    // Feature: match-clock-and-labels-fix, Property 5: Paused button, lock,
    // hold and back; other states' taps
    // Unlocked Paused taps in the top-left quadrant (x < w/2, y < h/2) return
    // RESUME; locked taps return NONE in every state; onBack(locked, PAUSED)
    // is true either way; unlocked taps in every non-PAUSED state equal F's
    // reference model. No assertion on Paused top-right or bottom half (they
    // change by design). The button-while-locked twin rig is
    // InputPolicyP22Test.mc.
    // **Validates: Requirements 3.7**
    // Observed on unfixed code (F): passes.

    // Concrete: (60, 70) and (119, 119) on 240x240 resume; onBack in PAUSED.
    (:test)
    function pausedTopLeftResumeConcrete(logger as Test.Logger) as Boolean {
        var ok = true;
        var pts = [[60, 70], [119, 119], [0, 0]] as Array<Array<Number>>;
        for (var i = 0; i < pts.size(); i++) {
            var a = QuadProp.tap(0, pts[i][0], pts[i][1], 240, 240, false);
            if (a != InputPolicy.RESUME) {
                logger.error("Property 5 failed: " + QuadProp.desc(0, pts[i][0], pts[i][1], 240, 240, false)
                    + " returned " + a + ", expected RESUME");
                ok = false;
            }
        }
        if (!InputPolicy.onBack(false, MatchState.PAUSED) || !InputPolicy.onBack(true, MatchState.PAUSED)) {
            logger.error("Property 5 failed: onBack in PAUSED not consumed (unlocked "
                + InputPolicy.onBack(false, MatchState.PAUSED) + ", locked "
                + InputPolicy.onBack(true, MatchState.PAUSED) + ")");
            ok = false;
        }
        return ok;
    }

    // Random unlocked top-left Paused taps return RESUME.
    (:test)
    function pausedTopLeftResumeProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < QuadProp.ITERATIONS; it++) {
            var seed = QuadProp.SEED_TOP_LEFT + it;
            var rng = new Prng(seed);
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = QuadProp.coord(rng, 0, w / 2 - 1);
            var y = QuadProp.coord(rng, 0, h / 2 - 1);
            var a = QuadProp.tap(page, x, y, w, h, scoreOn);
            if (a != InputPolicy.RESUME) {
                logger.error("Property 5 failed: seed " + seed + ", " + QuadProp.desc(page, x, y, w, h, scoreOn)
                    + " returned " + a + ", expected RESUME");
                return false;
            }
        }
        return true;
    }

    // Random locked taps in every state return NONE; onBack consumed in PAUSED.
    (:test)
    function lockedTapsNoneProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < QuadProp.ITERATIONS; it++) {
            var seed = QuadProp.SEED_LOCKED + it;
            var rng = new Prng(seed);
            var st = QuadProp.STATES[rng.intIn(0, QuadProp.STATES.size() - 1)];
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = QuadProp.coord(rng, 0, w - 1);
            var y = QuadProp.coord(rng, 0, h - 1);
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn);
            if (a != InputPolicy.NONE) {
                logger.error("Property 5 failed: seed " + seed + ", onTap(" + st + ", true, " + page + ", "
                    + x + ", " + y + ", " + w + ", " + h + ", " + scoreOn + ") returned " + a
                    + ", expected NONE");
                return false;
            }
            var locked = rng.bool();
            if (!InputPolicy.onBack(locked, MatchState.PAUSED)) {
                logger.error("Property 5 failed: seed " + seed + ", onBack(" + locked
                    + ", PAUSED) returned false");
                return false;
            }
        }
        return true;
    }

    // Random unlocked taps in non-PAUSED states equal F's reference model.
    (:test)
    function nonPausedTapsUnchangedProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < QuadProp.ITERATIONS; it++) {
            var seed = QuadProp.SEED_OTHER + it;
            var rng = new Prng(seed);
            var st = QuadProp.NON_PAUSED[rng.intIn(0, QuadProp.NON_PAUSED.size() - 1)];
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = QuadProp.coord(rng, 0, w - 1);
            var y = QuadProp.coord(rng, 0, h - 1);
            var a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn);
            var e = QuadProp.refNonPaused(st, page, x, w, scoreOn);
            if (a != e) {
                logger.error("Property 5 failed: seed " + seed + ", onTap(" + st + ", false, " + page + ", "
                    + x + ", " + y + ", " + w + ", " + h + ", " + scoreOn + ") returned " + a
                    + ", reference " + e);
                return false;
            }
        }
        return true;
    }
}
