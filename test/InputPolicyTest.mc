import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module InputPolicyTests {
    // Example tests for InputPolicy (task 8.1). Property 22 (lock gating, 8.2) and
    // the tap-half boundary examples (8.3) live in their own files.
    (:test)
    module InputPolicyTestHelpers {
        const W = 240;
        const H = 240;

        function checkTap(logger as Test.Logger, label as String, got as InputPolicy.Action,
                expected as InputPolicy.Action) as Boolean {
            if (got != expected) {
                logger.error(label + ": got " + got + ", expected " + expected);
                return false;
            }
            return true;
        }

        function checkNum(logger as Test.Logger, label as String, got as Number,
                expected as Number) as Boolean {
            if (got != expected) {
                logger.error(label + ": got " + got + ", expected " + expected);
                return false;
            }
            return true;
        }

        function checkBool(logger as Test.Logger, label as String, got as Boolean,
                expected as Boolean) as Boolean {
            if (got != expected) {
                logger.error(label + ": got " + got + ", expected " + expected);
                return false;
            }
            return true;
        }
    }

    // Paused Screen quadrants (bugfix Req 2.7): top-left resumes, top-right
    // stops, the whole bottom half ends the half. Locked taps do nothing.
    (:test)
    function inputPolicyPausedTapHalves(logger as Test.Logger) as Boolean {
        var w = InputPolicyTestHelpers.W;
        var h = InputPolicyTestHelpers.H;
        var ok = true;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused top-left",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 60, 30, w, h, false), InputPolicy.RESUME) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused top-right",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 180, 30, w, h, false), InputPolicy.STOP) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused top, x = w/2",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 120, 30, w, h, false), InputPolicy.STOP) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused bottom",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 120, 200, w, h, false), InputPolicy.END_HALF) && ok;
        // The score setting does not matter on the Paused Screen.
        ok = InputPolicyTestHelpers.checkTap(logger, "paused top, score on, left",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 10, 30, w, h, true), InputPolicy.RESUME) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused bottom, score on, right",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 230, 200, w, h, true), InputPolicy.END_HALF) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "paused bottom, score on, left",
            InputPolicy.onTap(MatchState.PAUSED, false, 0, 10, 200, w, h, true), InputPolicy.END_HALF) && ok;
        return ok;
    }

    // Primary Data Page with score on: left = home, right = away; other pages,
    // score off and other states give no goal (Req 12.2, 12.3, 12.7).
    (:test)
    function inputPolicyScoreTaps(logger as Test.Logger) as Boolean {
        var w = InputPolicyTestHelpers.W;
        var h = InputPolicyTestHelpers.H;
        var ok = true;
        ok = InputPolicyTestHelpers.checkTap(logger, "playing p0 left",
            InputPolicy.onTap(MatchState.PLAYING, false, 0, 20, 120, w, h, true), InputPolicy.GOAL_HOME) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "playing p0 right",
            InputPolicy.onTap(MatchState.PLAYING, false, 0, 220, 120, w, h, true), InputPolicy.GOAL_AWAY) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "playing p1 left",
            InputPolicy.onTap(MatchState.PLAYING, false, 1, 20, 120, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "playing p0 score off",
            InputPolicy.onTap(MatchState.PLAYING, false, 0, 20, 120, w, h, false), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "halftime",
            InputPolicy.onTap(MatchState.HALFTIME, false, 0, 20, 120, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "summary",
            InputPolicy.onTap(MatchState.SUMMARY, false, 0, 20, 120, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "save menu",
            InputPolicy.onTap(MatchState.SAVE_MENU, false, 0, 20, 120, w, h, true), InputPolicy.NONE) && ok;
        return ok;
    }

    // Pre-match taps dismiss the reminder.
    (:test)
    function inputPolicyPreMatchTapDismissesReminder(logger as Test.Logger) as Boolean {
        return InputPolicyTestHelpers.checkTap(logger, "pre-match",
            InputPolicy.onTap(MatchState.PRE_MATCH, false, 0, 120, 120,
                InputPolicyTestHelpers.W, InputPolicyTestHelpers.H, false),
            InputPolicy.DISMISS_REMINDER);
    }

    // Locked: every tap is NONE (Req 2.9, 7.4).
    (:test)
    function inputPolicyLockedTapsAreNone(logger as Test.Logger) as Boolean {
        var w = InputPolicyTestHelpers.W;
        var h = InputPolicyTestHelpers.H;
        var ok = true;
        ok = InputPolicyTestHelpers.checkTap(logger, "locked paused top",
            InputPolicy.onTap(MatchState.PAUSED, true, 0, 120, 30, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "locked paused bottom",
            InputPolicy.onTap(MatchState.PAUSED, true, 0, 120, 200, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "locked playing left",
            InputPolicy.onTap(MatchState.PLAYING, true, 0, 20, 120, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "locked playing right",
            InputPolicy.onTap(MatchState.PLAYING, true, 0, 220, 120, w, h, true), InputPolicy.NONE) && ok;
        ok = InputPolicyTestHelpers.checkTap(logger, "locked halftime",
            InputPolicy.onTap(MatchState.HALFTIME, true, 0, 120, 120, w, h, true), InputPolicy.NONE) && ok;
        return ok;
    }

    // Swipes: up = next, down = previous, cyclic; left/right and locked leave
    // the page unchanged (Req 3.4, 7.4).
    (:test)
    function inputPolicySwipePages(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = InputPolicyTestHelpers.checkNum(logger, "up 0/2",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 0, 2), 1) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "up 1/2 wraps",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 1, 2), 0) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "down 0/2 wraps",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_DOWN, 0, 2), 1) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "down 2/5",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_DOWN, 2, 5), 1) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "up 4/5 wraps",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 4, 5), 0) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "right",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_RIGHT, 1, 2), 1) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "left",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_LEFT, 0, 2), 0) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "single page",
            InputPolicy.onSwipe(false, InputPolicy.SWIPE_UP, 0, 1), 0) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "locked up",
            InputPolicy.onSwipe(true, InputPolicy.SWIPE_UP, 0, 2), 0) && ok;
        ok = InputPolicyTestHelpers.checkNum(logger, "locked down",
            InputPolicy.onSwipe(true, InputPolicy.SWIPE_DOWN, 1, 2), 1) && ok;
        return ok;
    }

    // Back: consumed during a Match and whenever locked; not consumed in
    // PreMatch, Summary and SaveMenu, which have their own back handling (Req 7.6).
    (:test)
    function inputPolicyBackConsumption(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = InputPolicyTestHelpers.checkBool(logger, "playing",
            InputPolicy.onBack(false, MatchState.PLAYING), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "paused",
            InputPolicy.onBack(false, MatchState.PAUSED), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "halftime",
            InputPolicy.onBack(false, MatchState.HALFTIME), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "pre-match",
            InputPolicy.onBack(false, MatchState.PRE_MATCH), false) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "summary",
            InputPolicy.onBack(false, MatchState.SUMMARY), false) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "save menu",
            InputPolicy.onBack(false, MatchState.SAVE_MENU), false) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "locked playing",
            InputPolicy.onBack(true, MatchState.PLAYING), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "locked paused",
            InputPolicy.onBack(true, MatchState.PAUSED), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "locked halftime",
            InputPolicy.onBack(true, MatchState.HALFTIME), true) && ok;
        return ok;
    }

    // Unmapped input (unknown keys, hold / KEY_MENU with no menu) is consumed
    // in every Match state and left to the system only in PreMatch
    // (in-match-focus-loss-hardening 2.4, 2.6, 3.7).
    (:test)
    function inputPolicyConsumesUnmapped(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = InputPolicyTestHelpers.checkBool(logger, "pre-match",
            InputPolicy.consumesUnmapped(MatchState.PRE_MATCH), false) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "playing",
            InputPolicy.consumesUnmapped(MatchState.PLAYING), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "paused",
            InputPolicy.consumesUnmapped(MatchState.PAUSED), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "halftime",
            InputPolicy.consumesUnmapped(MatchState.HALFTIME), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "full time",
            InputPolicy.consumesUnmapped(MatchState.FULL_TIME), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "shootout",
            InputPolicy.consumesUnmapped(MatchState.SHOOTOUT), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "summary",
            InputPolicy.consumesUnmapped(MatchState.SUMMARY), true) && ok;
        ok = InputPolicyTestHelpers.checkBool(logger, "save menu",
            InputPolicy.consumesUnmapped(MatchState.SAVE_MENU), true) && ok;
        return ok;
    }

    // ---- Property 6 (core part), in-match-focus-loss-hardening task 3.13 ----

    const P6_SEED_BASE = 70000;
    const P6_STEPS = 40;

    // One random trace over every intent (Save and Discard included, so the
    // trace returns to PreMatch and starts again) with the lock set at random
    // after every step. After every step consumesUnmapped(state) is true
    // exactly in the Match states, whatever the lock.
    function p6Trace(logger as Test.Logger, seed as Number) as Boolean {
        var rng = new Prng(seed);
        var time = new FakeTime(1000);
        var rec = new FakeRecorder(time);
        var settings = new SettingsModel(new MemoryStore());
        settings.load();
        var c = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(),
            time, settings);
        c.applyKnockout(rng.bool());
        c.applyHalfLength(rng.intIn(1, 5));
        for (var step = 1; step <= P6_STEPS; step++) {
            var a = rng.intIn(0, 19);
            switch (a) {
                case 0: c.onResumeTapped(); break;
                case 1: c.onStopTapped(); break;
                case 2: c.onEndHalfConfirmed(); break;
                case 3: c.onGoal(rng.bool()); break;
                case 4: c.onKick(rng.bool(), rng.bool()); break;
                case 5: c.onExtraTimeChosen(); break;
                case 6: c.onPenaltiesChosen(); break;
                case 7: c.onEndMatchConfirmed(); break;
                case 8: c.onEndShootoutConfirmed(); break;
                case 9: c.onSummaryDone(); break;
                case 10: c.onResumeChosen(); break;
                case 11: c.onSaveChosen(); break;
                case 12: c.onDiscardConfirmed(); break;
                case 13: c.onFullTimeEndMatch(); break;
                case 14:
                case 15:
                    time.advance(1000 * rng.intIn(1, 400));
                    c.tick();
                    break;
                default: c.onButton(); break;
            }
            c.setLocked(rng.bool());
            var s = c.getState();
            var match = s != MatchState.PRE_MATCH;
            if (InputPolicy.consumesUnmapped(s) != match) {
                logger.error("Property 6 seed " + seed + " step " + step + " action " + a
                    + " state " + s + " locked " + c.isLocked() + ": consumesUnmapped "
                    + InputPolicy.consumesUnmapped(s));
                return false;
            }
        }
        return true;
    }

    function p6Range(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        for (var i = from; i < to; i++) {
            ok = p6Trace(logger, P6_SEED_BASE + i) && ok;
        }
        return ok;
    }

    // Feature: in-match-focus-loss-hardening, Property 6: In-match input never falls through
    // Every state id crossed with both lock values, then random reachable
    // (state, lock) pairs.
    (:test)
    function inputPolicyConsumesUnmappedPropertyA(logger as Test.Logger) as Boolean {
        var ids = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
            MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU,
            MatchState.FULL_TIME, MatchState.SHOOTOUT] as Array<MatchState.Id>;
        var ok = true;
        for (var i = 0; i < ids.size(); i++) {
            for (var l = 0; l < 2; l++) {
                // The lock is not an input of consumesUnmapped: the rule holds
                // for both values by construction; both are listed so a
                // future lock parameter is caught here.
                var got = InputPolicy.consumesUnmapped(ids[i]);
                if (got != (ids[i] != MatchState.PRE_MATCH)) {
                    logger.error("Property 6 state " + ids[i] + " locked " + (l == 1)
                        + ": consumesUnmapped " + got);
                    ok = false;
                }
            }
        }
        return p6Range(logger, 0, 50) && ok;
    }
    // Feature: in-match-focus-loss-hardening, Property 6: In-match input never falls through
    (:test)
    function inputPolicyConsumesUnmappedPropertyB(logger as Test.Logger) as Boolean {
        return p6Range(logger, 50, 100);
    }
}
