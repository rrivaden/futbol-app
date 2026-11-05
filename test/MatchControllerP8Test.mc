// Feature: futbol-activity-tracker, Property 8: Resume after last End Half continues the clock
//
// For any clock value `c` at End Half in the last Period, after Resume the
// clock reads `c` and then advances with time, the Period number is unchanged
// and the recorder is started.
// Validates: Requirements 6.7, 6.8, 6.10
//
// Each iteration wires a MatchController to the fakes, picks Number of Periods
// (1-4) and Half Length, and plays every Period with random play / pause /
// resume-tap / Stop->Summary->SaveMenu->Resume steps and fake time advances,
// ending each Period with End Half (from Playing or Paused) and each Halftime
// with the button. At the last End Half it spends random time in Summary and
// SaveMenu (sometimes with a failed Save attempt), chooses Resume, plays on,
// and repeats End Half -> Resume 1-3 times before a final Save. In some
// Halftimes it also runs End Match -> Summary -> SaveMenu -> Resume (Req 6.10):
// back to Halftime with the same Period, the clock still frozen, the recorder
// started again (one start(): the Session timer runs in every Break), no addLap, periodStats() unchanged, GPS still off, and the
// halftime timer continuing from its value at End Match.
//
// An independent reference model (from design.md: state diagram, Req 6.7/6.8,
// "Lap marking") tracks the state, Period, Match Clock and the open Period's
// Playing Time (Session-timer time spent in Playing). Checked after every step:
// state, Period, clock and Playing Time agree with the model. Checked at each
// Resume from FINISHED: clock == frozen value c (time in Summary/SaveMenu not
// counted), Period unchanged, endReason cleared, recorder started, no addLap,
// periodStats() size unchanged (== Periods played) with the reopened Period's
// playingMs equal to its value at End Half; afterwards clock and playingMs grow
// from those values. Final Save: exactly Periods-played laps closed, numbered
// 1..N in order. Each iteration builds its own Prng from (base seed +
// iteration), so a failing seed logged here replays exactly with
// `new Prng(seed)`. Iterations are split by seed range across several (:test)
// functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerP8Tests {
    // Controller wired to fakes (mirrors P3Rig, without callbacks).
    (:test)
    class P8Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;

        function initialize(startMs as Number) {
            time = new FakeTime(startMs);
            rec = new FakeRecorder(time);
            met = new FakeMetrics(rec);
            gps = new FakeGps();
            alr = new FakeAlerts();
            settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, met, gps, alr, time, settings);
        }
    }

    // One iteration: rig, reference model, failure reporting.
    (:test)
    class P8Run {
        var r as P8Rig;
        var rng as Prng;
        var logger as Test.Logger;
        var seed as Number;
        var stepNo as Number = 0;
        var op as String = "init";

        // Reference model.
        var mState as MatchState.Id = MatchState.PRE_MATCH;
        var mReason as MatchState.EndReason? = null;
        var mPeriod as Number = 0;
        var mClock as Number = 0;
        var mRunning as Boolean = false;   // Match Clock runs
        var mPlay as Number = 0;           // open / last Period's Playing Time
        var numPeriods as Number = 1;

        function initialize(lg as Test.Logger, s as Number) {
            logger = lg;
            seed = s;
            rng = new Prng(s);
            r = new P8Rig(rng.intIn(0, 1000000));
        }

        function fail(msg as String) as Boolean {
            logger.error("Property 8 failed: seed " + seed + ", step " + stepNo + " (" + op + "): " + msg);
            return false;
        }

        function begin(o as String) as Void {
            stepNo++;
            op = o;
        }

        // Controller vs model after every step.
        function compare() as Boolean {
            var c = r.ctl;
            if (c.getState() != mState) {
                return fail("state " + c.getState() + " != model " + mState);
            }
            if (c.getPeriod() != mPeriod) {
                return fail("period " + c.getPeriod() + " != model " + mPeriod);
            }
            if (c.clockMs() != mClock) {
                return fail("clockMs " + c.clockMs() + " != model " + mClock);
            }
            if (c.periodPlayingMs() != mPlay) {
                return fail("periodPlayingMs " + c.periodPlayingMs() + " != model " + mPlay);
            }
            if ((mState == MatchState.SUMMARY || mState == MatchState.SAVE_MENU)
                    && c.endReason() != mReason) {
                return fail("endReason " + c.endReason() + " != model " + mReason);
            }
            return true;
        }

        function advance(ms as Number) as Boolean {
            begin("advance " + ms);
            r.time.advance(ms);
            if (mRunning) {
                mClock += ms;
            }
            if (mState == MatchState.PLAYING) {
                mPlay += ms;
            }
            return compare();
        }

        function genAdvance() as Number {
            var kind = rng.intIn(0, 3);
            if (kind == 0) {
                return rng.intIn(0, 1000);
            } else if (kind == 3) {
                return rng.intIn(0, 30 * 60000);
            }
            return rng.intIn(0, 5 * 60000);
        }

        // Random activity inside a Period (state Playing or Paused on entry and exit).
        function playPhase(steps as Number) as Boolean {
            var c = r.ctl;
            for (var i = 0; i < steps; i++) {
                var k = rng.intIn(0, 9);
                if (k < 2) {
                    begin("button");
                    c.onButton();
                    mState = mState == MatchState.PLAYING ? MatchState.PAUSED : MatchState.PLAYING;
                    if (!compare()) {
                        return false;
                    }
                } else if (k < 3) {
                    begin("resumeTap");
                    c.onResumeTapped();
                    if (mState == MatchState.PAUSED) {
                        mState = MatchState.PLAYING;
                    }
                    if (!compare()) {
                        return false;
                    }
                } else if (k < 4) {
                    begin("tick");
                    c.tick();
                    if (!compare()) {
                        return false;
                    }
                } else if (k < 5 && mState == MatchState.PAUSED && rng.intIn(0, 2) == 0) {
                    if (!stopAndResume()) {
                        return false;
                    }
                } else {
                    if (!advance(genAdvance())) {
                        return false;
                    }
                }
            }
            return true;
        }

        // Paused -> Stop -> Summary(STOPPED) -> SaveMenu -> Resume: the clock keeps
        // running throughout (Req 6.7), Playing Time does not grow until Resume.
        function stopAndResume() as Boolean {
            var c = r.ctl;
            begin("stopTap");
            c.onStopTapped();
            mState = MatchState.SUMMARY;
            mReason = MatchState.STOPPED;
            if (!compare() || !advance(genAdvance())) {
                return false;
            }
            begin("summaryDone");
            c.onSummaryDone();
            mState = MatchState.SAVE_MENU;
            if (!compare() || !advance(genAdvance())) {
                return false;
            }
            begin("resumeChosen (STOPPED)");
            c.onResumeChosen();
            mState = MatchState.PLAYING;
            mReason = null;
            return compare();
        }

        function endHalf() as Boolean {
            begin("endHalf from " + mState);
            r.ctl.onEndHalfConfirmed();
            mRunning = false;
            if (mPeriod < numPeriods) {
                mState = MatchState.HALFTIME;
            } else {
                mState = MatchState.SUMMARY;
                mReason = MatchState.FINISHED;
            }
            return compare();
        }

        // periodStats() has `n` entries and the last one has playingMs == mPlay.
        function checkStats(n as Number) as Boolean {
            var all = r.ctl.periodStats();
            if (all.size() != n) {
                return fail("periodStats size " + all.size() + " != " + n);
            }
            var last = all[n - 1];
            if (last.period != mPeriod) {
                return fail("last periodStats period " + last.period + " != " + mPeriod);
            }
            if (last.playingMs != mPlay) {
                return fail("last periodStats playingMs " + last.playingMs + " != model " + mPlay);
            }
            return true;
        }

        // From Summary(FINISHED) in the last Period: time in Summary and SaveMenu
        // (optional failed Save), then Resume. Checks Property 8 at Resume.
        function resumeAfterLastEndHalf() as Boolean {
            var c = r.ctl;
            var frozen = mClock;
            var playBefore = mPlay;
            var laps = r.rec.count("addLap");
            if (!checkStats(numPeriods) || !advance(genAdvance())) {
                return false;
            }
            begin("summaryDone (FINISHED)");
            c.onSummaryDone();
            mState = MatchState.SAVE_MENU;
            if (!compare() || !advance(genAdvance())) {
                return false;
            }
            if (rng.intIn(0, 3) == 0) {
                begin("failed save");
                r.rec.failSave = true;
                var ok = c.onSaveChosen();
                r.rec.failSave = false;
                if (ok) {
                    return fail("save returned true with failSave");
                }
                if (!compare() || !advance(genAdvance())) {
                    return false;
                }
            }
            if (c.clockMs() != frozen) {
                return fail("clock moved in Summary/SaveMenu: " + c.clockMs() + " != " + frozen);
            }
            begin("resumeChosen (FINISHED)");
            c.onResumeChosen();
            mState = MatchState.PLAYING;
            mReason = null;
            mRunning = true;
            if (!compare()) {
                return false;
            }
            if (c.clockMs() != frozen) {
                return fail("clock after Resume " + c.clockMs() + " != frozen " + frozen);
            }
            if (c.getPeriod() != numPeriods) {
                return fail("period after Resume " + c.getPeriod() + " != " + numPeriods);
            }
            if (c.endReason() != null) {
                return fail("endReason not cleared after Resume");
            }
            if (!r.rec.started) {
                return fail("recorder not started after Resume");
            }
            if (r.rec.count("addLap") != laps) {
                return fail("addLap called on Resume");
            }
            if (mPlay != playBefore || !checkStats(numPeriods)) {
                return false;
            }
            // The clock and the reopened Period's Playing Time grow from there.
            var ms = rng.intIn(1, 10 * 60000);
            if (!advance(ms)) {
                return false;
            }
            if (c.clockMs() != frozen + ms) {
                return fail("clock after Resume+" + ms + " is " + c.clockMs() + ", expected " + (frozen + ms));
            }
            if (c.periodPlayingMs() != playBefore + ms) {
                return fail("playingMs after Resume+" + ms + " is " + c.periodPlayingMs()
                    + ", expected " + (playBefore + ms));
            }
            return checkStats(numPeriods);
        }

        // In Halftime after Period mPeriod: End Match, time in Summary/SaveMenu,
        // Resume. Checks the Resume-after-End-Match half of the property.
        function endMatchAndResume() as Boolean {
            var c = r.ctl;
            var frozen = mClock;
            var ht = c.halftimeMs();
            var laps = r.rec.count("addLap");
            var starts = r.rec.count("start");
            begin("endMatch");
            c.onEndMatchConfirmed();
            mState = MatchState.SUMMARY;
            mReason = MatchState.ENDED_AT_HALFTIME;
            if (!compare() || !checkStats(mPeriod) || !advance(genAdvance())) {
                return false;
            }
            if (c.halftimeMs() != 0) {
                return fail("halftimeMs " + c.halftimeMs() + " outside Halftime");
            }
            begin("summaryDone (ENDED_AT_HALFTIME)");
            c.onSummaryDone();
            mState = MatchState.SAVE_MENU;
            if (!compare() || !advance(genAdvance())) {
                return false;
            }
            begin("resumeChosen (ENDED_AT_HALFTIME)");
            c.onResumeChosen();
            mState = MatchState.HALFTIME;
            mReason = null;
            if (!compare() || !checkStats(mPeriod)) {
                return false;
            }
            if (c.clockMs() != frozen || c.endReason() != null) {
                return fail("after Resume: clock " + c.clockMs() + " (frozen " + frozen + "), endReason "
                    + c.endReason());
            }
            // The Session timer runs in every Break: Resume to Halftime makes
            // exactly one start() (in-match-focus-loss-hardening) and no addLap.
            if (!r.rec.started || r.rec.count("start") != starts + 1 || r.rec.count("addLap") != laps) {
                return fail("recorder started=" + r.rec.started + ", start +" + (r.rec.count("start") - starts)
                    + ", addLap +" + (r.rec.count("addLap") - laps) + " on Resume to Halftime (expected started, +1, +0)");
            }
            if (r.gps.enabled) {
                return fail("GPS on after Resume to Halftime");
            }
            if (c.halftimeMs() != ht) {
                return fail("halftimeMs after Resume " + c.halftimeMs() + " != " + ht + " at End Match");
            }
            var ms = rng.intIn(1, 5 * 60000);
            if (!advance(ms)) {
                return false;
            }
            if (c.halftimeMs() != ht + ms) {
                return fail("halftimeMs after Resume+" + ms + " is " + c.halftimeMs() + ", expected " + (ht + ms));
            }
            return true;
        }
        function run() as Boolean {
            var c = r.ctl;
            numPeriods = rng.intIn(1, 4);
            begin("numPeriods " + numPeriods);
            if (!c.applyNumPeriods(numPeriods)) {
                return fail("rejected in PreMatch");
            }
            c.applyHalfLength(rng.intIn(1, 60));
            begin("kickoff");
            c.onButton();
            mState = MatchState.PLAYING;
            mPeriod = 1;
            mRunning = true;
            if (!compare()) {
                return false;
            }
            for (var p = 1; p <= numPeriods; p++) {
                if (p > 1) {
                    if (!advance(genAdvance())) {   // Halftime
                        return false;
                    }
                    if (rng.intIn(0, 1) == 0 && !endMatchAndResume()) {
                        return false;
                    }
                    begin("button (next Period)");
                    c.onButton();
                    mState = MatchState.PLAYING;
                    mPeriod = p;
                    mClock = 0;
                    mRunning = true;
                    mPlay = 0;
                    if (!compare()) {
                        return false;
                    }
                }
                if (!playPhase(rng.intIn(1, 12)) || !endHalf()) {
                    return false;
                }
            }
            var rounds = rng.intIn(1, 3);
            for (var i = 0; i < rounds; i++) {
                if (!resumeAfterLastEndHalf() || !playPhase(rng.intIn(0, 10)) || !endHalf()) {
                    return false;
                }
            }
            begin("summaryDone + save");
            c.onSummaryDone();
            mState = MatchState.SAVE_MENU;
            if (!compare() || !checkStats(numPeriods)) {
                return false;
            }
            if (!c.onSaveChosen()) {
                return fail("save failed");
            }
            var laps = r.rec.closedLaps;
            if (laps.size() != numPeriods) {
                return fail("closed laps " + laps.size() + " != " + numPeriods);
            }
            for (var j = 0; j < laps.size(); j++) {
                if (laps[j][0] != j + 1) {
                    return fail("lap " + j + " period " + laps[j][0] + " != " + (j + 1));
                }
            }
            if (r.rec.count("addLap") != numPeriods - 1) {
                return fail("addLap count " + r.rec.count("addLap") + " != " + (numPeriods - 1));
            }
            return true;
        }
    }

    (:test)
    module P8Prop {
        const ITERATIONS_PER_TEST = 25;
        const SEED = 88000;

        // Runs iterations [from, from + count) of the property.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            for (var it = from; it < from + count; it++) {
                if (!new P8Run(logger, SEED + it).run()) {
                    return false;
                }
            }
            return true;
        }
    }

    (:test)
    function matchControllerP8ResumeAfterLastEndHalfSeeds0(logger as Test.Logger) as Boolean {
        return P8Prop.run(logger, 0, P8Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP8ResumeAfterLastEndHalfSeeds1(logger as Test.Logger) as Boolean {
        return P8Prop.run(logger, P8Prop.ITERATIONS_PER_TEST, P8Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP8ResumeAfterLastEndHalfSeeds2(logger as Test.Logger) as Boolean {
        return P8Prop.run(logger, 2 * P8Prop.ITERATIONS_PER_TEST, P8Prop.ITERATIONS_PER_TEST);
    }

    (:test)
    function matchControllerP8ResumeAfterLastEndHalfSeeds3(logger as Test.Logger) as Boolean {
        return P8Prop.run(logger, 3 * P8Prop.ITERATIONS_PER_TEST, P8Prop.ITERATIONS_PER_TEST);
    }
}
