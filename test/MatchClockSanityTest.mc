import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchClockSanityTests {
    // Minimal sanity checks for MatchClock (task 4.1). The full property test is task 4.2.
    (:test)
    function matchClockSanityTest(logger as Test.Logger) as Boolean {
        var t = new FakeTime(1000);
        var c = new MatchClock(t);
        var ok = true;
        ok = ok && !c.isRunning() && c.valueMs() == 0 && c.stoppageMs(1) == 0;
        c.start();
        t.advance(30000);
        ok = ok && c.isRunning() && c.valueMs() == 30000;
        c.start(); // repeated start keeps the running value
        t.advance(30000);
        ok = ok && c.valueMs() == 60000 && c.stoppageMs(1) == 0;
        t.advance(5000);
        ok = ok && c.stoppageMs(1) == 5000;
        c.stop();
        t.advance(10000);
        ok = ok && !c.isRunning() && c.valueMs() == 65000;
        c.stop(); // repeated stop changes nothing
        ok = ok && c.valueMs() == 65000;
        c.start(); // continues from frozen value (Req 6.8)
        ok = ok && c.valueMs() == 65000;
        t.advance(1000);
        ok = ok && c.valueMs() == 66000 && c.stoppageMs(1) == 6000 && c.stoppageMs(60) == 0;
        c.reset();
        ok = ok && !c.isRunning() && c.valueMs() == 0;
        if (!ok) {
            logger.error("MatchClock sanity check failed");
        }
        return ok;
    }
}
