import Toybox.Lang;
import Toybox.Test;
// Example tests for task 8.3: tap-half boundaries (Req 2.5, 12.7).
// Paused Screen quadrants (integer w/2, h/2; bugfix Req 2.7): y >= h/2 ->
// END_HALF; else x < w/2 -> RESUME; else STOP.
// Playing page 0: score on -> x < w/2 GOAL_HOME else GOAL_AWAY; score off ->
// NONE. Controller-level examples feed the InputPolicy action into a
// MatchController (ScoreRig from MatchControllerScoreTest.mc).
//
// Everything lives in one module so the file adds a single member to the
// globals module (the device limit is 253).
(:test)
module TapHalvesTest {
    function check(logger as Test.Logger, label as String, got as InputPolicy.Action,
            expected as InputPolicy.Action) as Boolean {
        if (got != expected) {
            logger.error(label + ": got " + got + ", expected " + expected);
            return false;
        }
        return true;
    }

    function paused(x as Number, y as Number, w as Number, h as Number) as InputPolicy.Action {
        return InputPolicy.onTap(MatchState.PAUSED, false, 0, x, y, w, h, false);
    }

    function playing(x as Number, y as Number, w as Number, h as Number,
            scoreOn as Boolean) as InputPolicy.Action {
        return InputPolicy.onTap(MatchState.PLAYING, false, 0, x, y, w, h, scoreOn);
    }

    // Reference model of the Paused quadrants (bugfix Req 2.7).
    function pausedRef(x as Number, y as Number, w as Number, h as Number) as InputPolicy.Action {
        if (y >= h / 2) {
            return InputPolicy.END_HALF;
        }
        return (x < w / 2) ? InputPolicy.RESUME : InputPolicy.STOP;
    }

    // Paused boundary checks for one w x h screen: every combination of
    // x in {0, w/2 - 1, w/2, w/2 + 1, w - 1} and
    // y in {0, h/2 - 1, h/2, h/2 + 1, h - 1} against the reference model.
    function checkPausedSize(logger as Test.Logger, w as Number, h as Number) as Boolean {
        var xs = [0, w / 2 - 1, w / 2, w / 2 + 1, w - 1] as Array<Number>;
        var ys = [0, h / 2 - 1, h / 2, h / 2 + 1, h - 1] as Array<Number>;
        var tag = w + "x" + h + " ";
        var ok = true;
        for (var i = 0; i < xs.size(); i++) {
            for (var j = 0; j < ys.size(); j++) {
                ok = check(logger, tag + "(" + xs[i] + "," + ys[j] + ")", paused(xs[i], ys[j], w, h),
                    pausedRef(xs[i], ys[j], w, h)) && ok;
            }
        }
        // Spot checks of the reference itself at the quadrant corners.
        ok = check(logger, tag + "ref top-left", pausedRef(w / 2 - 1, h / 2 - 1, w, h), InputPolicy.RESUME) && ok;
        ok = check(logger, tag + "ref top-right", pausedRef(w / 2, h / 2 - 1, w, h), InputPolicy.STOP) && ok;
        ok = check(logger, tag + "ref bottom", pausedRef(0, h / 2, w, h), InputPolicy.END_HALF) && ok;
        return ok;
    }

    // Playing page 0 x-boundary checks for one w x h screen.
    function checkScoreSize(logger as Test.Logger, w as Number, h as Number) as Boolean {
        var mid = w / 2;
        var y = h / 2;
        var tag = w + "x" + h + " ";
        var xs = [mid - 1, mid, mid + 1] as Array<Number>;
        var on = [InputPolicy.GOAL_HOME, InputPolicy.GOAL_AWAY, InputPolicy.GOAL_AWAY]
            as Array<InputPolicy.Action>;
        var ok = true;
        for (var i = 0; i < xs.size(); i++) {
            ok = check(logger, tag + "score off x=" + xs[i], playing(xs[i], y, w, h, false),
                InputPolicy.NONE) && ok;
            ok = check(logger, tag + "score on x=" + xs[i], playing(xs[i], y, w, h, true),
                on[i]) && ok;
        }
        return ok;
    }

    // Applies an InputPolicy action to the controller the way the in-match
    // delegate does.
    function dispatch(r as ScoreRig, a as InputPolicy.Action) as Void {
        if (a == InputPolicy.RESUME) {
            r.ctl.onResumeTapped();
        } else if (a == InputPolicy.STOP) {
            r.ctl.onStopTapped();
        } else if (a == InputPolicy.GOAL_HOME) {
            r.ctl.onGoal(true);
        } else if (a == InputPolicy.GOAL_AWAY) {
            r.ctl.onGoal(false);
        }
    }

    // Paused quadrant boundaries for round 240x240 (vivoactive3m) and 218x218,
    // odd sizes and rectangular sizes.
    (:test)
    function pausedHalves(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = checkPausedSize(logger, 240, 240) && ok;
        ok = checkPausedSize(logger, 218, 218) && ok;
        ok = checkPausedSize(logger, 241, 241) && ok;
        ok = checkPausedSize(logger, 240, 241) && ok;
        ok = checkPausedSize(logger, 176, 280) && ok;
        ok = checkPausedSize(logger, 280, 176) && ok;
        return ok;
    }

    // Playing page 0 at x = w/2 - 1, w/2, w/2 + 1: score off -> NONE,
    // score on -> GOAL_HOME, GOAL_AWAY, GOAL_AWAY.
    (:test)
    function scoreHalves(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = checkScoreSize(logger, 240, 240) && ok;
        ok = checkScoreSize(logger, 241, 241) && ok;
        ok = checkScoreSize(logger, 176, 280) && ok;
        ok = checkScoreSize(logger, 281, 176) && ok;
        return ok;
    }

    // Controller level, Paused: tap at (w/2 - 1, h/2 - 1) resumes; tap at
    // (w/2, h/2 - 1) stops (Summary); taps at y = h/2 (any x) map to END_HALF,
    // which the delegate confirms before calling onEndHalfConfirmed().
    (:test)
    function controllerPausedTaps(logger as Test.Logger) as Boolean {
        var w = 240;
        var h = 240;
        var r = new ScoreRig(false);
        r.ctl.onButton();   // Playing
        r.ctl.onButton();   // Paused
        var ok = true;
        var xs = [0, w / 2 - 1, w / 2, w - 1] as Array<Number>;
        for (var i = 0; i < xs.size(); i++) {
            var a = paused(xs[i], h / 2, w, h);
            ok = check(logger, "bottom tap x=" + xs[i], a, InputPolicy.END_HALF) && ok;
            dispatch(r, a);   // not confirmed: nothing happens
        }
        if (r.ctl.getState() != MatchState.PAUSED) {
            logger.error("unconfirmed End half: state " + r.ctl.getState() + ", expected PAUSED");
            ok = false;
        }
        dispatch(r, paused(w / 2 - 1, h / 2 - 1, w, h));
        if (r.ctl.getState() != MatchState.PLAYING) {
            logger.error("top-left tap: state " + r.ctl.getState() + ", expected PLAYING");
            ok = false;
        }
        r.ctl.onButton();   // Paused again
        dispatch(r, paused(w / 2, h / 2 - 1, w, h));
        if (r.ctl.getState() != MatchState.SUMMARY || r.ctl.endReason() != MatchState.STOPPED) {
            logger.error("top-right tap: state " + r.ctl.getState() + ", expected SUMMARY(STOPPED)");
            ok = false;
        }
        // Confirmed End half from Paused in Period 1 of 2: Halftime.
        var e = new ScoreRig(false);
        e.ctl.onButton();
        e.ctl.onButton();
        if (paused(w / 2, h / 2, w, h) == InputPolicy.END_HALF) {
            e.ctl.onEndHalfConfirmed();
        }
        if (e.ctl.getState() != MatchState.HALFTIME) {
            logger.error("confirmed End half: state " + e.ctl.getState() + ", expected HALFTIME");
            ok = false;
        }
        return ok;
    }

    // Controller level, score off: Playing-page taps change nothing; score
    // on: the boundary taps land as home, away.
    (:test)
    function controllerScoreTaps(logger as Test.Logger) as Boolean {
        var w = 240;
        var h = 240;
        var ok = true;
        var off = new ScoreRig(false);
        off.ctl.onButton();
        var m = off.mark();
        dispatch(off, playing(w / 2 - 1, 120, w, h, off.ctl.scoreEnabled()));
        dispatch(off, playing(w / 2, 120, w, h, off.ctl.scoreEnabled()));
        // Even a goal reaching the controller with score off is a no-op.
        off.ctl.onGoal(true);
        if (!off.unchangedSince(m) || off.ctl.homeScore() != null || off.ctl.awayScore() != null
                || off.ctl.getState() != MatchState.PLAYING) {
            logger.error("score off: recorder calls/goal ticks changed or score set: home "
                + off.ctl.homeScore() + ", away " + off.ctl.awayScore());
            ok = false;
        }
        var on = new ScoreRig(true);
        on.ctl.onButton();
        dispatch(on, playing(w / 2 - 1, 120, w, h, on.ctl.scoreEnabled()));
        dispatch(on, playing(w / 2, 120, w, h, on.ctl.scoreEnabled()));
        dispatch(on, playing(w / 2 + 1, 120, w, h, on.ctl.scoreEnabled()));
        if (on.ctl.homeScore() != 1 || on.ctl.awayScore() != 2) {
            logger.error("score on: got " + on.ctl.homeScore() + "-" + on.ctl.awayScore()
                + ", expected 1-2");
            ok = false;
        }
        return ok;
    }
}
