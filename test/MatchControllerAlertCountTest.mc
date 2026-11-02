import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerAlertCountTests {
    // Example test for MatchController.alertCount(): it starts at 0, goes up
    // by exactly one each time tick() fires the end-of-half alert (in step with
    // AlertPort.endOfHalf), does not change on further ticks, and is never
    // reset (it keeps counting into the next Period).
    (:test)
    function matchControllerAlertCountTracksEndOfHalfAlerts(logger as Test.Logger) as Boolean {
        var time = new FakeTime(1000);
        var rec = new FakeRecorder(time);
        var met = new FakeMetrics(rec);
        var gps = new FakeGps();
        var alr = new FakeAlerts();
        var settings = new SettingsModel(new MemoryStore());
        settings.load();
        var ctl = new MatchController(rec, met, gps, alr, time, settings);
        var halfMs = settings.halfLength() * 60000;
        var ok = true;

        ok = AlertCheck.check(logger, ctl.alertCount() == 0, "starts at 0") && ok;
        ctl.onButton();   // PreMatch -> Playing, Period 1
        time.advance(halfMs - 1000);
        ctl.tick();
        ok = AlertCheck.check(logger, ctl.alertCount() == 0, "no alert before Half Length") && ok;
        time.advance(1000);
        ctl.tick();
        ok = AlertCheck.check(logger, ctl.alertCount() == 1, "1 after the alert fires") && ok;
        ok = AlertCheck.check(logger, alr.endOfHalfCount == 1, "alert port called once") && ok;
        time.advance(5000);
        ctl.tick();
        ctl.tick();
        ok = AlertCheck.check(logger, ctl.alertCount() == 1, "unchanged by later ticks") && ok;

        // Next Period: the counter keeps counting.
        ctl.onEndHalfConfirmed();
        ok = AlertCheck.check(logger, ctl.getState() == MatchState.HALFTIME, "in Halftime") && ok;
        ctl.onButton();   // Halftime -> Playing, Period 2
        ok = AlertCheck.check(logger, ctl.alertCount() == 1, "not reset by the next Period") && ok;
        time.advance(halfMs);
        ctl.tick();
        ok = AlertCheck.check(logger, ctl.alertCount() == 2, "2 after the second half's alert") && ok;
        ok = AlertCheck.check(logger, alr.endOfHalfCount == 2, "alert port called twice") && ok;
        return ok;
    }

    (:test)
    module AlertCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error("alertCount: " + msg);
            }
            return cond;
        }
    }
}
