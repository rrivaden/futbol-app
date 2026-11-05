import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module PeriodStatsSanityTests {
    // Minimal sanity checks for PeriodStatsAccumulator (task 5.1). The null-not-zero
    // property test is task 5.2. Playing Time comes from the pitch stopwatch, so
    // the time On pitch is driven with setPhase() on a FakeTime (in-match-focus-
    // loss-hardening 3.9); the expected values are the same as with the former
    // timerTimeMs baselines.
    (:test)
    module PeriodStatsSanity {
        function snap(distM as Float?, hr as Number?, sp as Float?) as MetricsSnapshot {
            var m = new MetricsSnapshot();
            m.distanceM = distM;
            m.hr = hr;
            m.speedMps = sp;
            return m;
        }
    }

    (:test)
    function periodStatsSanityTest(logger as Test.Logger) as Boolean {
        var t = new FakeTime(0);
        var a = new PeriodStatsAccumulator(t);
        var ok = true;

        // Period 1: samples while On pitch count, others are ignored.
        a.beginPeriod(1, PeriodStatsSanity.snap(0.0, null, null));
        a.setPhase(true, false, PeriodStatsSanity.snap(0.0, null, null));
        t.advance(1000);
        a.sample(PeriodStatsSanity.snap(5.0, 100, 2.0), true);
        t.advance(1000);
        a.sample(PeriodStatsSanity.snap(10.0, 151, 3.5), true);
        a.setPhase(false, false, PeriodStatsSanity.snap(10.0, null, null));
        a.sample(PeriodStatsSanity.snap(10.0, 200, 9.0), false);
        a.setPhase(true, false, PeriodStatsSanity.snap(10.0, null, null));
        t.advance(1000);
        a.sample(PeriodStatsSanity.snap(12.0, null, null), true);
        var live = a.current(PeriodStatsSanity.snap(12.0, null, null), 4000);
        ok = ok && a.isOpen() && live.playingMs == 3000 && live.stoppageMs == 0;
        var p1 = a.endPeriod(PeriodStatsSanity.snap(12.0, null, null), 70000, 1);
        ok = ok && p1.period == 1 && p1.durationMs == 70000 && p1.stoppageMs == 10000;
        ok = ok && p1.playingMs == 3000 && p1.avgHr == 126 && p1.maxHr == 151;
        ok = ok && p1.maxSpeedMps == 3.5 && p1.distanceM == 12.0;
        ok = ok && !a.isOpen() && a.records().size() == 1;

        // Playing time is clamped to the Match Clock.
        a.beginPeriod(2, PeriodStatsSanity.snap(12.0, null, null));
        t.advance(7000);
        var p2 = a.endPeriod(PeriodStatsSanity.snap(null, null, null), 5000, 45);
        ok = ok && p2.playingMs == 5000 && p2.distanceM == null && p2.avgHr == null;
        ok = ok && p2.maxHr == null && p2.maxSpeedMps == null && p2.stoppageMs == 0;
        a.setPhase(false, false, PeriodStatsSanity.snap(null, null, null));

        // Not On pitch throughout: all physical stats null.
        a.beginPeriod(3, PeriodStatsSanity.snap(50.0, null, null));
        t.advance(9000);
        var p3 = a.endPeriod(PeriodStatsSanity.snap(60.0, 120, 1.0), 9000, 45);
        ok = ok && p3.playingMs == 0 && p3.distanceM == null && p3.avgHr == null;

        // Reopen continues the same record; no new record is allocated.
        a.beginPeriod(4, PeriodStatsSanity.snap(60.0, null, null));
        a.setPhase(true, false, PeriodStatsSanity.snap(60.0, null, null));
        t.advance(1000);
        a.sample(PeriodStatsSanity.snap(61.0, 90, 1.0), true);
        a.setPhase(false, false, PeriodStatsSanity.snap(61.0, null, null));
        a.endPeriod(PeriodStatsSanity.snap(61.0, null, null), 2000, 45);
        a.reopen();
        a.setPhase(true, false, PeriodStatsSanity.snap(61.0, null, null));
        t.advance(1000);
        a.sample(PeriodStatsSanity.snap(62.0, 110, 4.0), true);
        var p4 = a.endPeriod(PeriodStatsSanity.snap(62.0, null, null), 3000, 45);
        ok = ok && a.records().size() == 4 && p4.period == 4 && p4.playingMs == 2000;
        ok = ok && p4.avgHr == 100 && p4.maxHr == 110 && p4.maxSpeedMps == 4.0;

        // No more than 4 records.
        a.beginPeriod(5, PeriodStatsSanity.snap(62.0, null, null));
        t.advance(1000);
        a.endPeriod(PeriodStatsSanity.snap(63.0, null, null), 1000, 45);
        ok = ok && a.records().size() == 4 && !a.isOpen();

        if (!ok) {
            logger.error("PeriodStatsAccumulator sanity check failed");
        }
        return ok;
    }
}
