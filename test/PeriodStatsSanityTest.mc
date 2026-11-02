import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module PeriodStatsSanityTests {
    // Minimal sanity checks for PeriodStatsAccumulator (task 5.1). The null-not-zero
    // property test is task 5.2.
    (:test)
    module PeriodStatsSanity {
        function snap(timerMs as Number?, distM as Float?, hr as Number?, sp as Float?) as MetricsSnapshot {
            var m = new MetricsSnapshot();
            m.timerTimeMs = timerMs;
            m.distanceM = distM;
            m.hr = hr;
            m.speedMps = sp;
            return m;
        }
    }

    (:test)
    function periodStatsSanityTest(logger as Test.Logger) as Boolean {
        var a = new PeriodStatsAccumulator();
        var ok = true;

        // Period 1: samples while running count, paused ones are ignored.
        a.beginPeriod(1, PeriodStatsSanity.snap(0, 0.0, null, null));
        a.sample(PeriodStatsSanity.snap(1000, 5.0, 100, 2.0), true);
        a.sample(PeriodStatsSanity.snap(2000, 10.0, 151, 3.5), true);
        a.sample(PeriodStatsSanity.snap(2000, 10.0, 200, 9.0), false);
        a.sample(PeriodStatsSanity.snap(3000, 12.0, null, null), true);
        var live = a.current(PeriodStatsSanity.snap(3000, 12.0, null, null), 4000);
        ok = ok && a.isOpen() && live.playingMs == 3000 && live.stoppageMs == 0;
        var p1 = a.endPeriod(PeriodStatsSanity.snap(3000, 12.0, null, null), 70000, 1);
        ok = ok && p1.period == 1 && p1.durationMs == 70000 && p1.stoppageMs == 10000;
        ok = ok && p1.playingMs == 3000 && p1.avgHr == 126 && p1.maxHr == 151;
        ok = ok && p1.maxSpeedMps == 3.5 && p1.distanceM == 12.0;
        ok = ok && !a.isOpen() && a.records().size() == 1;

        // Playing time is clamped to the Match Clock.
        a.beginPeriod(2, PeriodStatsSanity.snap(3000, 12.0, null, null));
        var p2 = a.endPeriod(PeriodStatsSanity.snap(10000, null, null, null), 5000, 45);
        ok = ok && p2.playingMs == 5000 && p2.distanceM == null && p2.avgHr == null;
        ok = ok && p2.maxHr == null && p2.maxSpeedMps == null && p2.stoppageMs == 0;

        // Paused throughout: all physical stats null even with samples.
        a.beginPeriod(3, PeriodStatsSanity.snap(10000, 50.0, null, null));
        var p3 = a.endPeriod(PeriodStatsSanity.snap(10000, 60.0, 120, 1.0), 9000, 45);
        ok = ok && p3.playingMs == 0 && p3.distanceM == null && p3.avgHr == null;

        // Reopen continues the same record; no new record is allocated.
        a.beginPeriod(4, PeriodStatsSanity.snap(10000, 60.0, null, null));
        a.sample(PeriodStatsSanity.snap(11000, 61.0, 90, 1.0), true);
        a.endPeriod(PeriodStatsSanity.snap(11000, 61.0, null, null), 2000, 45);
        a.reopen();
        a.sample(PeriodStatsSanity.snap(12000, 62.0, 110, 4.0), true);
        var p4 = a.endPeriod(PeriodStatsSanity.snap(12000, 62.0, null, null), 3000, 45);
        ok = ok && a.records().size() == 4 && p4.period == 4 && p4.playingMs == 2000;
        ok = ok && p4.avgHr == 100 && p4.maxHr == 110 && p4.maxSpeedMps == 4.0;

        // No more than 4 records.
        a.beginPeriod(5, PeriodStatsSanity.snap(12000, 62.0, null, null));
        a.endPeriod(PeriodStatsSanity.snap(13000, 63.0, null, null), 1000, 45);
        ok = ok && a.records().size() == 4 && !a.isOpen();

        if (!ok) {
            logger.error("PeriodStatsAccumulator sanity check failed");
        }
        return ok;
    }
}
