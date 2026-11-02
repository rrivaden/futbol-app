// Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
//
// For any screen size w, h in [100, 500] and tap (x, y) inside it,
// onTap(SHOOTOUT, false, ...) returns the Kick action for team
// x < w/2 ? home : away and result y < h/2 ? scored : missed. In every state,
// including FULL_TIME and SHOOTOUT, a locked tap returns NONE and a locked
// swipe keeps the page. onBack is true in PLAYING, PAUSED, HALFTIME,
// FULL_TIME and SHOOTOUT, locked or not. Taps in other states map as before
// this feature.
// **Validates: Requirements 5.2, 5.10, 6.9, 11.6, 11.7**
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed replays with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module InputPolicyShootoutPropertyTests {
    const ITERATIONS = 200;
    const SEED_QUAD = 41000;
    const SEED_LOCKED = 42000;
    const SEED_OTHER = 43000;
    const ALL_STATES = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
        MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU, MatchState.FULL_TIME,
        MatchState.SHOOTOUT] as Array<MatchState.Id>;
    const NON_SHOOTOUT = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
        MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU,
        MatchState.FULL_TIME] as Array<MatchState.Id>;
    const BACK_CONSUMED = [MatchState.PLAYING, MatchState.PAUSED, MatchState.HALFTIME,
        MatchState.FULL_TIME, MatchState.SHOOTOUT] as Array<MatchState.Id>;

    // Value in [lo, hi], biased towards both ends.
    function coord(rng as Prng, lo as Number, hi as Number) as Number {
        var k = rng.intIn(0, 3);
        if (k == 0) {
            return lo;
        } else if (k == 1) {
            return hi;
        }
        return rng.intIn(lo, hi);
    }

    function refShootout(x as Number, y as Number, w as Number, h as Number) as InputPolicy.Action {
        if (x < w / 2) {
            return (y < h / 2) ? InputPolicy.KICK_HOME_SCORED : InputPolicy.KICK_HOME_MISSED;
        }
        return (y < h / 2) ? InputPolicy.KICK_AWAY_SCORED : InputPolicy.KICK_AWAY_MISSED;
    }

    // Reference model of unlocked taps outside SHOOTOUT, as before this
    // feature: Paused quadrants; goals on page 0 in PLAYING with score on;
    // DISMISS_REMINDER for any PRE_MATCH tap; NONE elsewhere (FULL_TIME too).
    function refOther(state as MatchState.Id, page as Number, x as Number, y as Number,
            w as Number, h as Number, scoreOn as Boolean) as InputPolicy.Action {
        if (state == MatchState.PAUSED) {
            if (y >= h / 2) {
                return InputPolicy.END_HALF;
            }
            return (x < w / 2) ? InputPolicy.RESUME : InputPolicy.STOP;
        }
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

    function desc(state as MatchState.Id, locked as Boolean, page as Number, x as Number,
            y as Number, w as Number, h as Number, scoreOn as Boolean) as String {
        return "onTap(" + state + ", " + locked + ", " + page + ", " + x + ", " + y + ", " + w + ", "
            + h + ", " + scoreOn + ")";
    }

    // Boundaries at x = w/2 - 1, w/2 and y = h/2 - 1, h/2 on one screen.
    function checkBoundaries(logger as Test.Logger, w as Number, h as Number) as Boolean {
        var mx = w / 2;
        var my = h / 2;
        // [x, y, expected]
        var cases = [
            [mx - 1, my - 1, InputPolicy.KICK_HOME_SCORED],
            [mx, my - 1, InputPolicy.KICK_AWAY_SCORED],
            [mx - 1, my, InputPolicy.KICK_HOME_MISSED],
            [mx, my, InputPolicy.KICK_AWAY_MISSED],
            [0, 0, InputPolicy.KICK_HOME_SCORED],
            [w - 1, 0, InputPolicy.KICK_AWAY_SCORED],
            [0, h - 1, InputPolicy.KICK_HOME_MISSED],
            [w - 1, h - 1, InputPolicy.KICK_AWAY_MISSED]
        ] as Array<Array<Number>>;
        var ok = true;
        for (var i = 0; i < cases.size(); i++) {
            var c = cases[i];
            var a = InputPolicy.onTap(MatchState.SHOOTOUT, false, 0, c[0], c[1], w, h, true);
            if (a != c[2]) {
                logger.error("Property 14 failed: " + desc(MatchState.SHOOTOUT, false, 0, c[0], c[1], w, h, true)
                    + " returned " + a + ", expected " + c[2]);
                ok = false;
            }
            var l = InputPolicy.onTap(MatchState.SHOOTOUT, true, 0, c[0], c[1], w, h, true);
            if (l != InputPolicy.NONE) {
                logger.error("Property 14 failed: " + desc(MatchState.SHOOTOUT, true, 0, c[0], c[1], w, h, true)
                    + " returned " + l + ", expected NONE");
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
    // Boundary examples on 240x240 and 218x218.
    (:test)
    function shootoutQuadrantBoundaries(logger as Test.Logger) as Boolean {
        var ok = checkBoundaries(logger, 240, 240);
        return checkBoundaries(logger, 218, 218) && ok;
    }

    // Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
    // Random unlocked Shootout taps give the quadrant's Kick action.
    (:test)
    function shootoutQuadrantsProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ITERATIONS; it++) {
            var seed = SEED_QUAD + it;
            var rng = new Prng(seed);
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = coord(rng, 0, w - 1);
            var y = coord(rng, 0, h - 1);
            var a = InputPolicy.onTap(MatchState.SHOOTOUT, false, page, x, y, w, h, scoreOn);
            var e = refShootout(x, y, w, h);
            if (a != e) {
                logger.error("Property 14 failed: seed " + seed + ", "
                    + desc(MatchState.SHOOTOUT, false, page, x, y, w, h, scoreOn) + " returned " + a
                    + ", expected " + e);
                return false;
            }
        }
        return true;
    }

    // Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
    // Locked taps are NONE and locked swipes keep the page in every state;
    // onBack is true in the five in-match states, locked or not.
    (:test)
    function shootoutLockAndBackProperty(logger as Test.Logger) as Boolean {
        var seen = [false, false] as Array<Boolean>;   // FULL_TIME, SHOOTOUT drawn
        for (var it = 0; it < ITERATIONS; it++) {
            var seed = SEED_LOCKED + it;
            var rng = new Prng(seed);
            var st = ALL_STATES[rng.intIn(0, ALL_STATES.size() - 1)];
            if (st == MatchState.FULL_TIME) {
                seen[0] = true;
            } else if (st == MatchState.SHOOTOUT) {
                seen[1] = true;
            }
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = coord(rng, 0, w - 1);
            var y = coord(rng, 0, h - 1);
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn);
            if (a != InputPolicy.NONE) {
                logger.error("Property 14 failed: seed " + seed + ", " + desc(st, true, page, x, y, w, h, scoreOn)
                    + " returned " + a + ", expected NONE");
                return false;
            }
            var dir = rng.intIn(0, 3);
            var count = rng.intIn(1, 4);
            var p = rng.intIn(0, count - 1);
            var np = InputPolicy.onSwipe(true, dir, p, count);
            if (np != p) {
                logger.error("Property 14 failed: seed " + seed + ", onSwipe(true, " + dir + ", " + p + ", "
                    + count + ") returned " + np);
                return false;
            }
            var bs = BACK_CONSUMED[rng.intIn(0, BACK_CONSUMED.size() - 1)];
            var locked = rng.bool();
            if (!InputPolicy.onBack(locked, bs)) {
                logger.error("Property 14 failed: seed " + seed + ", onBack(" + locked + ", " + bs
                    + ") returned false");
                return false;
            }
        }
        // Every in-match state, both lock values, once each.
        for (var i = 0; i < BACK_CONSUMED.size(); i++) {
            if (!InputPolicy.onBack(false, BACK_CONSUMED[i]) || !InputPolicy.onBack(true, BACK_CONSUMED[i])) {
                logger.error("Property 14 failed: onBack not consumed in state " + BACK_CONSUMED[i]);
                return false;
            }
        }
        if (!seen[0] || !seen[1]) {
            logger.error("Property 14: vacuous lock run (FULL_TIME " + seen[0] + ", SHOOTOUT " + seen[1] + ")");
            return false;
        }
        return true;
    }

    // Feature: extra-time-and-penalties, Property 14: Shootout tap quadrants and lock
    // Unlocked taps outside SHOOTOUT match the pre-feature reference model.
    (:test)
    function nonShootoutTapsUnchangedProperty(logger as Test.Logger) as Boolean {
        for (var it = 0; it < ITERATIONS; it++) {
            var seed = SEED_OTHER + it;
            var rng = new Prng(seed);
            var st = NON_SHOOTOUT[rng.intIn(0, NON_SHOOTOUT.size() - 1)];
            var w = rng.intIn(100, 500);
            var h = rng.intIn(100, 500);
            var page = rng.intIn(0, 3);
            var scoreOn = rng.bool();
            var x = coord(rng, 0, w - 1);
            var y = coord(rng, 0, h - 1);
            var a = InputPolicy.onTap(st, false, page, x, y, w, h, scoreOn);
            var e = refOther(st, page, x, y, w, h, scoreOn);
            if (a != e) {
                logger.error("Property 14 failed: seed " + seed + ", " + desc(st, false, page, x, y, w, h, scoreOn)
                    + " returned " + a + ", reference " + e);
                return false;
            }
        }
        return true;
    }
}
