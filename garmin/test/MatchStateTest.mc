import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchStateTests {
    // Example test for MatchState.allows (task 5.3): the full state x intent table
    // against the design's state diagram. Rows are states in Id order; columns are
    // intents in Intent order:
    // BUTTON, RESUME_TAP, STOP_TAP, END_HALF, SUMMARY_DONE, SAVE, DISCARD, RESUME, GOAL, UNDO,
    // END_MATCH, EXTRA_TIME, PENALTIES, KICK, UNDO_KICK, END_SHOOTOUT
    // (extra-time-and-penalties adds the FULL_TIME and SHOOTOUT rows and the
    // last five columns.)
    (:test)
    function matchStateAllowsTableMatchesDiagram(logger as Test.Logger) as Boolean {
        var states = [
            MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
            MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU,
            MatchState.FULL_TIME, MatchState.SHOOTOUT
        ] as Array<MatchState.Id>;
        var intents = [
            MatchState.BUTTON, MatchState.RESUME_TAP, MatchState.STOP_TAP, MatchState.END_HALF,
            MatchState.SUMMARY_DONE, MatchState.SAVE, MatchState.DISCARD, MatchState.RESUME,
            MatchState.GOAL, MatchState.UNDO, MatchState.END_MATCH,
            MatchState.EXTRA_TIME, MatchState.PENALTIES, MatchState.KICK, MatchState.UNDO_KICK,
            MatchState.END_SHOOTOUT
        ] as Array<MatchState.Intent>;
        var t = true;
        var f = false;
        var expected = [
            //  BTN RTAP STAP ENDH SDONE SAVE DISC RES  GOAL UNDO ENDM ET PEN KICK UKICK ENDS
            [t, f, f, f, f, f, f, f, f, f, f, f, f, f, f, f], // PRE_MATCH
            [t, f, f, t, f, f, f, f, t, t, f, f, f, f, f, f], // PLAYING
            [t, t, t, t, f, f, f, f, t, t, f, f, f, f, f, f], // PAUSED
            [t, f, f, f, f, f, f, f, f, f, t, f, f, f, f, f], // HALFTIME
            [t, f, f, f, t, f, f, f, f, f, f, f, f, f, f, f], // SUMMARY
            [f, f, f, f, f, t, t, t, f, f, f, f, f, f, f, f], // SAVE_MENU
            [f, f, f, f, f, f, f, f, f, f, t, t, t, f, f, f], // FULL_TIME
            [f, f, f, f, f, f, f, f, f, f, f, f, f, t, t, t]  // SHOOTOUT
        ] as Array<Array<Boolean>>;
        var ok = true;
        for (var si = 0; si < states.size(); si++) {
            for (var ii = 0; ii < intents.size(); ii++) {
                var got = MatchState.allows(states[si], intents[ii]);
                if (got != expected[si][ii]) {
                    logger.error("allows(state " + si + ", intent " + ii + ") = " + got
                        + ", expected " + expected[si][ii]);
                    ok = false;
                }
            }
        }
        return ok;
    }
}
