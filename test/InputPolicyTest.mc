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
}
