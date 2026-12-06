import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module ScoreTrackerSanityTests {
    // Minimal sanity checks for ScoreTracker (task 4.8). The full property test is
    // Property 16 (task 7.14).
    (:test)
    function scoreTrackerSanityTest(logger as Test.Logger) as Boolean {
        var s = new ScoreTracker();
        var ok = s.home() == 0 && s.away() == 0;
        // Undo on empty history returns false and changes nothing.
        ok = ok && !s.undo() && s.home() == 0 && s.away() == 0;
        s.addGoal(true);
        s.addGoal(false);
        s.addGoal(true);
        ok = ok && s.home() == 2 && s.away() == 1;
        // Undo removes the most recent goal (home), then the away goal.
        ok = ok && s.undo() && s.home() == 1 && s.away() == 1;
        ok = ok && s.undo() && s.home() == 1 && s.away() == 0;
        ok = ok && s.undo() && s.home() == 0 && s.away() == 0;
        ok = ok && !s.undo();
        if (!ok) {
            logger.error("ScoreTracker basic sanity check failed");
        }
        return ok;
    }
    // At the 255 cap addGoal for that side is a no-op; the other side is unaffected
    // and undo removes the last goal actually recorded.
    (:test)
    function scoreTrackerCapTest(logger as Test.Logger) as Boolean {
        var s = new ScoreTracker();
        for (var i = 0; i < 255; i++) {
            s.addGoal(true);
        }
        var ok = s.home() == 255;
        s.addGoal(true);
        ok = ok && s.home() == 255 && s.away() == 0;
        s.addGoal(false);
        ok = ok && s.away() == 1;
        s.addGoal(true);
        ok = ok && s.home() == 255;
        // Last recorded goal is the away goal, not the ignored home goals.
        ok = ok && s.undo() && s.home() == 255 && s.away() == 0;
        ok = ok && s.undo() && s.home() == 254 && s.away() == 0;
        if (!ok) {
            logger.error("ScoreTracker cap check failed");
        }
        return ok;
    }
}
