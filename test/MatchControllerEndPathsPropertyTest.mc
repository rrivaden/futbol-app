import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerEndPathsPropertyTests {
    // Property 13 (extra-time-and-penalties task 5.11; Req 1.3, 2.10, 6.5,
    // 7.5-7.9, 11.5). One iteration drives a Match to one end path (seed
    // index mod 7):
    //   0 Stop in a random Period (STOPPED)
    //   1 End half on the last regulation half, Knockout off (FINISHED)
    //   2 End match in FULL_TIME, after regulation or ET (FINISHED)
    //   3 End match in regulation Halftime (ENDED_AT_HALFTIME)
    //   4 End match in the ET Break (ENDED_AT_HALFTIME)
    //   5 End match in ET Halftime (ENDED_AT_HALFTIME)
    //   6 End shootout (ENDED_AT_SHOOTOUT)
    // Checks: summaryElapsedMs() equals the metrics elapsed time at the end
    // through random advances and ticks in SUMMARY and SAVE_MENU; Resume
    // returns to the right state (see resumeCheck); Elapsed is live again.
    const SEED_BASE = 61300;
    const PATHS = 7;

    (:test)
    class EpRun {
        var time as FakeTime;
        var rec as FakeRecorder;
        var gps as FakeGps;
        var ctl as MatchController;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var path as Number;
        var step as Number = 0;
        var halfLen as Number;
        var etLen as Number;
        // Break kind and Break timer read just before End match in a Break.
        var bkAtEnd as Periods.BreakKind? = null;
        var brkAtEnd as Number = -1;

        function initialize(s as Number, lg as Test.Logger, p as Number) {
            seed = s;
            logger = lg;
            path = p;
            rng = new Prng(s);
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            gps = new FakeGps();
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), gps, new FakeAlerts(), time,
                settings);
            halfLen = rng.intIn(1, 45);
            etLen = rng.intIn(1, halfLen);   // ET Length is 1..Half Length
            ctl.applyHalfLength(halfLen);
            ctl.applyEtLength(etLen);
            ctl.applyScoreEnabled(rng.bool());
            ctl.applyKnockout(p != 1);
        }

        function fail(msg as String) as Boolean {
            logger.error("seed " + seed + " path " + path + " step " + step + " state "
                + ctl.getState() + " period " + ctl.getPeriod() + ": " + msg);
            return false;
        }

        function advanceTick(maxSec as Number) as Void {
            step++;
            time.advance(1000 * (rng.next() % maxSec) + 1);
            ctl.tick();
        }

        // Kickoff from PRE_MATCH / HALFTIME, then random play and pauses.
        function playPeriod() as Boolean {
            if (ctl.getState() == MatchState.HALFTIME) {
                advanceTick(600);
            }
            var p = ctl.getPeriod();
            ctl.onButton();
            if (ctl.getState() != MatchState.PLAYING || ctl.getPeriod() != p + 1) {
                return fail("kickoff");
            }
            var n = rng.intIn(1, 4);
            for (var i = 0; i < n; i++) {
                advanceTick(halfLen * 40);
                if (rng.next() % 3 == 0) {
                    ctl.onButton();   // pause toggle
                }
                if (ctl.scoreEnabled() && rng.bool()) {
                    ctl.onGoal(rng.bool());
                }
            }
            return true;
        }

        function endHalf(want as MatchState.Id) as Boolean {
            step++;
            ctl.onEndHalfConfirmed();
            return ctl.getState() == want ? true : fail("End half, want " + want);
        }

        // Regulation 1H + 2H to FULL_TIME (Knockout on), optionally through ET.
        function toFullTime(withEt as Boolean) as Boolean {
            if (!playPeriod() || !endHalf(MatchState.HALFTIME)
                    || !playPeriod() || !endHalf(MatchState.FULL_TIME)) {
                return false;
            }
            if (withEt) {
                ctl.onExtraTimeChosen();
                if (ctl.getState() != MatchState.HALFTIME || !playPeriod()
                        || !endHalf(MatchState.HALFTIME) || !playPeriod()
                        || !endHalf(MatchState.FULL_TIME)) {
                    return fail("ET");
                }
            }
            return true;
        }

        function endInBreak() as Void {
            advanceTick(600);
            bkAtEnd = ctl.breakKind();
            brkAtEnd = ctl.halftimeMs();
            ctl.onEndMatchConfirmed();
        }

        // Drives to the end path's SUMMARY.
        function reachEnd() as Boolean {
            if (path == 0) {
                var k = rng.intIn(1, 4);
                for (var p = 1; p < k; p++) {
                    if (!playPeriod()) {
                        return false;
                    }
                    var st = p == 2 ? MatchState.FULL_TIME : MatchState.HALFTIME;
                    if (!endHalf(st)) {
                        return false;
                    }
                    if (p == 2) {
                        ctl.onExtraTimeChosen();
                    }
                }
                if (!playPeriod()) {
                    return false;
                }
                if (ctl.getState() == MatchState.PLAYING) {
                    ctl.onButton();
                }
                ctl.onStopTapped();
            } else if (path == 1) {
                if (!playPeriod() || !endHalf(MatchState.HALFTIME) || !playPeriod()
                        || !endHalf(MatchState.SUMMARY)) {
                    return false;
                }
            } else if (path == 2) {
                if (!toFullTime(rng.bool())) {
                    return false;
                }
                advanceTick(300);
                ctl.onEndMatchConfirmed();
            } else if (path == 3) {
                if (!playPeriod() || !endHalf(MatchState.HALFTIME)) {
                    return false;
                }
                endInBreak();
            } else if (path == 4 || path == 5) {
                if (!toFullTime(false)) {
                    return false;
                }
                ctl.onExtraTimeChosen();
                if (ctl.getState() != MatchState.HALFTIME) {
                    return fail("ET Break");
                }
                if (path == 5 && (!playPeriod() || !endHalf(MatchState.HALFTIME))) {
                    return false;
                }
                endInBreak();
            } else {
                if (!toFullTime(rng.bool())) {
                    return false;
                }
                ctl.onPenaltiesChosen();
                if (ctl.getState() != MatchState.SHOOTOUT) {
                    return fail("Penalties");
                }
                var kicks = rng.next() % 12;
                for (var i = 0; i < kicks; i++) {
                    step++;
                    if (rng.next() % 5 == 0) {
                        ctl.onUndoKick();
                    } else {
                        ctl.onKick(rng.bool(), rng.bool());
                    }
                }
                ctl.onEndShootoutConfirmed();
            }
            return ctl.getState() == MatchState.SUMMARY ? true : fail("no SUMMARY");
        }

        function wantReason() as MatchState.EndReason {
            if (path == 0) {
                return MatchState.STOPPED;
            }
            if (path <= 2) {
                return MatchState.FINISHED;
            }
            return path == 6 ? MatchState.ENDED_AT_SHOOTOUT : MatchState.ENDED_AT_HALFTIME;
        }

        // Random advances and ticks; summaryElapsedMs() must stay frozen.
        function holdFrozen(frozen as Number?, what as String) as Boolean {
            var n = rng.intIn(1, 4);
            for (var i = 0; i < n; i++) {
                advanceTick(3600);
                var e = ctl.summaryElapsedMs();
                if (e != frozen) {
                    return fail(what + ": elapsed " + e + " != frozen " + frozen);
                }
            }
            return true;
        }

        function run() as Boolean {
            if (!reachEnd()) {
                return false;
            }
            var frozen = rec.elapsedMs();
            if (frozen == null || ctl.endReason() != wantReason()) {
                return fail("end reason " + ctl.endReason());
            }
            // State captured at the end.
            var period = ctl.getPeriod();
            var clock = ctl.clockMs();
            var bk = bkAtEnd;
            var brk = brkAtEnd;
            var np = ctl.numPeriods();
            var sh = ctl.shootout();
            var kh = sh == null ? -1 : sh.kicks(true);
            var ka = sh == null ? -1 : sh.kicks(false);
            var ksz = sh == null ? -1 : sh.size();
            if (ctl.summaryElapsedMs() != frozen || !holdFrozen(frozen, "SUMMARY")) {
                return fail("SUMMARY elapsed");
            }
            ctl.onSummaryDone();
            if (ctl.getState() != MatchState.SAVE_MENU) {
                return fail("SAVE_MENU");
            }
            if (!holdFrozen(frozen, "SAVE_MENU")) {
                return false;
            }
            var calls = rec.calls.size();
            var gpsCalls = gps.enableCalls + gps.disableCalls;
            var reason = ctl.endReason();
            step++;
            ctl.onResumeChosen();
            if (ctl.getPeriod() != period || ctl.endReason() != null) {
                return fail("Resume period " + ctl.getPeriod() + " / reason " + ctl.endReason());
            }
            var st = ctl.getState();
            if (reason == MatchState.STOPPED || reason == MatchState.FINISHED) {
                if (st != MatchState.PLAYING || !gps.enabled) {
                    return fail("Resume not PLAYING with GPS on");
                }
                if (reason == MatchState.FINISHED && ctl.clockMs() != clock) {
                    return fail("clock " + ctl.clockMs() + " != frozen " + clock);
                }
                var c0 = ctl.clockMs();
                var d = 1000 + rng.next() % 60000;
                time.advance(d);
                ctl.tick();
                if (ctl.clockMs() != c0 + d) {
                    return fail("clock not running");
                }
            } else if (reason == MatchState.ENDED_AT_HALFTIME) {
                if (st != MatchState.HALFTIME || ctl.breakKind() != bk || ctl.halftimeMs() != brk
                        || ctl.numPeriods() != np) {
                    return fail("Resume HALFTIME kind " + ctl.breakKind() + " / " + bk + " break "
                        + ctl.halftimeMs() + " / " + brk + " n " + ctl.numPeriods() + " / " + np);
                }
                var d2 = 1000 + rng.next() % 60000;
                time.advance(d2);
                ctl.tick();
                if (ctl.halftimeMs() != brk + d2) {
                    return fail("Break timer not continuing");
                }
            } else {
                var sh2 = ctl.shootout();
                if (st != MatchState.SHOOTOUT || sh2 == null || sh2.size() != ksz
                        || sh2.kicks(true) != kh || sh2.kicks(false) != ka) {
                    return fail("Resume SHOOTOUT kicks");
                }
            }
            if (reason == MatchState.ENDED_AT_HALFTIME || reason == MatchState.ENDED_AT_SHOOTOUT) {
                // Resume restarts the Session timer: exactly one recorder
                // call (start), no GPS call.
                if (rec.calls.size() != calls + 1 || !rec.calls[calls].equals("start")
                        || gps.enableCalls + gps.disableCalls != gpsCalls) {
                    return fail("port calls on Resume");
                }
            }
            // Elapsed is live again.
            advanceTick(600);
            var live = ctl.summaryElapsedMs();
            var now = rec.elapsedMs();
            if (live == null || now == null || live != now || live <= frozen) {
                return fail("elapsed not live: " + live + " vs " + now + " frozen " + frozen);
            }
            return true;
        }
    }

    // Runs seeds [from, to); every iteration covers path (i mod 7).
    function runRange(logger as Test.Logger, from as Number, to as Number) as Boolean {
        var ok = true;
        for (var i = from; i < to; i++) {
            var r = new EpRun(SEED_BASE + i, logger, i % PATHS);
            if (!r.run()) {
                ok = false;
            }
        }
        return ok;
    }

    // Feature: extra-time-and-penalties, Property 13: Every end path freezes Elapsed and Resume round-trips
    (:test)
    function endPathsA(logger as Test.Logger) as Boolean {
        return runRange(logger, 0, 50);
    }

    // Feature: extra-time-and-penalties, Property 13: Every end path freezes Elapsed and Resume round-trips
    (:test)
    function endPathsB(logger as Test.Logger) as Boolean {
        return runRange(logger, 50, 100);
    }
}
