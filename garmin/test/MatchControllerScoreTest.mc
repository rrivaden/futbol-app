import Toybox.Lang;
import Toybox.Test;

// Example tests for MatchController task 7.3: goals, undo, position recording
// and the score read model (Req 11.3-11.5, 12.2-12.5, 12.7; Assumption 9).

// Controller wired to fakes (mirrors FlowRig).
(:test)
class ScoreRig {
    var time as FakeTime;
    var rec as FakeRecorder;
    var met as FakeMetrics;
    var gps as FakeGps;
    var alr as FakeAlerts;
    var settings as SettingsModel;
    var ctl as MatchController;
    var updates as Number = 0;

    function initialize(scoreOn as Boolean) {
        time = new FakeTime(1000);
        rec = new FakeRecorder(time);
        met = new FakeMetrics(rec);
        gps = new FakeGps();
        alr = new FakeAlerts();
        settings = new SettingsModel(new MemoryStore());
        settings.load();
        settings.setScoreEnabled(scoreOn);
        ctl = new MatchController(rec, met, gps, alr, time, settings);
        ctl.setOnUpdate(method(:onUpdate));
    }

    function onUpdate() as Void {
        updates++;
    }

    // Recorder calls and goal ticks so far, for "nothing happened" checks.
    function mark() as Array<Number> {
        return [rec.calls.size(), alr.goalTickCount] as Array<Number>;
    }

    function unchangedSince(m as Array<Number>) as Boolean {
        return rec.calls.size() == m[0] && alr.goalTickCount == m[1];
    }

    // True if a Session was created with (want) or without score fields.
    function scoreFieldsCreated(want as Boolean) as Boolean {
        var f = rec.createdFields;
        return f != null && f.scoreFields == want;
    }

    // Session fields written by the last setSessionFields call match the
    // controller's scores.
    function fieldsMatch(home as Number?, away as Number?) as Boolean {
        return rec.home == home && rec.away == away
            && ctl.homeScore() == home && ctl.awayScore() == away;
    }
}

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerScoreTests {
    (:test)
    module ScoreCheck {
        function check(logger as Test.Logger, cond as Boolean, msg as String) as Boolean {
            if (!cond) {
                logger.error(msg);
            }
            return cond;
        }
    }

    // Goal taps in Playing and Paused (Req 12.2, 12.3, 12.5): home/away counts,
    // one goalTick per goal, setSessionFields carries the new scores.
    (:test)
    function matchControllerGoalHomeAwayPushesFields(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        r.ctl.onButton();
        var ok = true;
        ok = ScoreCheck.check(logger, r.ctl.scoreEnabled() && r.fieldsMatch(0, 0),
            "kickoff scores not 0-0") && ok;
        ok = ScoreCheck.check(logger, r.scoreFieldsCreated(true),
            "score fields not created") && ok;
        var n = r.rec.count("setSessionFields");
        var u = r.updates;
        r.ctl.onGoal(true);
        ok = ScoreCheck.check(logger, r.fieldsMatch(1, 0), "home goal not 1-0") && ok;
        ok = ScoreCheck.check(logger, r.alr.goalTickCount == 1, "no goalTick") && ok;
        ok = ScoreCheck.check(logger, r.rec.count("setSessionFields") == n + 1, "fields not pushed") && ok;
        ok = ScoreCheck.check(logger, r.updates > u, "no update callback") && ok;
        r.ctl.onButton();   // Paused
        r.ctl.onGoal(false);
        r.ctl.onGoal(false);
        ok = ScoreCheck.check(logger, r.ctl.getState() == MatchState.PAUSED, "goal changed state") && ok;
        ok = ScoreCheck.check(logger, r.fieldsMatch(1, 2), "away goals not 1-2") && ok;
        ok = ScoreCheck.check(logger, r.alr.goalTickCount == 3, "goalTick count " + r.alr.goalTickCount) && ok;
        ok = ScoreCheck.check(logger, r.rec.count("setSessionFields") == n + 3, "fields not pushed per goal") && ok;
        return ok;
    }

    // Score off at match start (Req 12.7): taps change nothing, no score fields;
    // turning the setting on mid-match affects only the next Match (Assumption 9).
    (:test)
    function matchControllerGoalNoOpWhenScoreOff(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(false);
        r.ctl.onButton();
        var ok = true;
        ok = ScoreCheck.check(logger, !r.ctl.scoreEnabled() && r.ctl.score() == null, "score enabled") && ok;
        ok = ScoreCheck.check(logger, r.fieldsMatch(null, null), "score fields not null") && ok;
        ok = ScoreCheck.check(logger, r.scoreFieldsCreated(false),
            "score fields created") && ok;
        var m = r.mark();
        r.ctl.onGoal(true);
        r.ctl.onGoal(false);
        ok = ScoreCheck.check(logger, r.unchangedSince(m), "goal acted with score off") && ok;
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal(), "undo true with score off") && ok;

        ok = ScoreCheck.check(logger, r.ctl.applyScoreEnabled(true) && r.settings.scoreEnabled(),
            "setting not saved") && ok;
        r.ctl.onGoal(true);
        ok = ScoreCheck.check(logger, !r.ctl.scoreEnabled() && r.unchangedSince(m),
            "mid-match toggle created a score") && ok;

        // The next Match uses the new setting.
        r.ctl.onButton();
        r.ctl.onStopTapped();
        r.ctl.onSummaryDone();
        ok = ScoreCheck.check(logger, r.ctl.onSaveChosen(), "save failed") && ok;
        r.ctl.onButton();
        ok = ScoreCheck.check(logger, r.ctl.scoreEnabled() && r.fieldsMatch(0, 0), "next match has no score") && ok;
        return ok;
    }

    // Score on at start, then off mid-match: this Match keeps its score.
    (:test)
    function matchControllerScoreToggleOffMidMatchKeepsScore(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        r.ctl.onButton();
        r.ctl.onGoal(true);
        var m = r.mark();
        r.ctl.applyScoreEnabled(false);
        var ok = true;
        ok = ScoreCheck.check(logger, r.unchangedSince(m), "toggle pushed fields") && ok;
        r.ctl.onGoal(true);
        ok = ScoreCheck.check(logger, r.ctl.scoreEnabled() && r.fieldsMatch(2, 0), "score lost after toggle") && ok;
        ok = ScoreCheck.check(logger, !r.settings.scoreEnabled(), "setting not off") && ok;
        return ok;
    }

    // Locked (Req 7.4, 12.2, 12.3): goal taps do nothing.
    (:test)
    function matchControllerGoalNoOpWhenLocked(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        r.ctl.onButton();
        r.ctl.setLocked(true);
        var m = r.mark();
        r.ctl.onGoal(true);
        r.ctl.onGoal(false);
        var ok = true;
        ok = ScoreCheck.check(logger, r.unchangedSince(m) && r.fieldsMatch(0, 0), "goal acted while locked") && ok;
        r.ctl.setLocked(false);
        r.ctl.onGoal(false);
        ok = ScoreCheck.check(logger, r.fieldsMatch(0, 1) && r.alr.goalTickCount == 1, "goal after unlock") && ok;
        return ok;
    }

    // Goals and undo outside a Period are no-ops: PreMatch, Halftime, Summary,
    // SaveMenu (MatchState.allows GOAL/UNDO only in Playing/Paused).
    (:test)
    function matchControllerGoalNoOpOutsidePeriod(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        var m = r.mark();
        r.ctl.onGoal(true);
        var ok = true;
        ok = ScoreCheck.check(logger, r.unchangedSince(m) && !r.ctl.onUndoGoal() && r.ctl.homeScore() == null,
            "goal acted in PreMatch") && ok;

        r.ctl.onButton();
        r.ctl.onGoal(true);   // 1-0 in Period 1
        r.time.advance(60000);
        r.ctl.onEndHalfConfirmed();
        ok = ScoreCheck.check(logger, r.ctl.getState() == MatchState.HALFTIME, "not Halftime") && ok;
        m = r.mark();
        r.ctl.onGoal(false);
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal(), "undo in Halftime") && ok;
        ok = ScoreCheck.check(logger, r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal acted in Halftime") && ok;

        r.ctl.onButton();
        r.ctl.onEndHalfConfirmed();   // last Period -> Summary
        ok = ScoreCheck.check(logger, r.ctl.getState() == MatchState.SUMMARY, "not Summary") && ok;
        m = r.mark();
        r.ctl.onGoal(false);
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal(), "undo in Summary") && ok;
        ok = ScoreCheck.check(logger, r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal acted in Summary") && ok;

        r.ctl.onSummaryDone();
        ok = ScoreCheck.check(logger, r.ctl.getState() == MatchState.SAVE_MENU, "not SaveMenu") && ok;
        r.ctl.onGoal(true);
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal(), "undo in SaveMenu") && ok;
        ok = ScoreCheck.check(logger, r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal acted in SaveMenu") && ok;

        // Final scores reach the saved activity (Req 12.5).
        ok = ScoreCheck.check(logger, r.ctl.onSaveChosen() && r.rec.saved && r.rec.home == 1 && r.rec.away == 0,
            "final score not saved") && ok;
        return ok;
    }

    // Undo (Req 12.4, 12.5): removes the most recent goal whatever its side,
    // pushes the fields, and returns false with nothing changed when empty.
    (:test)
    function matchControllerUndoGoal(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        r.ctl.onButton();
        var m = r.mark();
        var ok = true;
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal(), "undo true with no goals") && ok;
        ok = ScoreCheck.check(logger, r.unchangedSince(m), "empty undo acted") && ok;

        r.ctl.onGoal(true);
        r.ctl.onGoal(false);
        r.ctl.onGoal(true);   // 2-1, last goal home
        var n = r.rec.count("setSessionFields");
        var ticks = r.alr.goalTickCount;
        ok = ScoreCheck.check(logger, r.ctl.onUndoGoal() && r.fieldsMatch(1, 1), "undo not 1-1") && ok;
        ok = ScoreCheck.check(logger, r.rec.count("setSessionFields") == n + 1, "undo did not push fields") && ok;
        ok = ScoreCheck.check(logger, r.alr.goalTickCount == ticks, "undo vibrated") && ok;
        ok = ScoreCheck.check(logger, r.ctl.onUndoGoal() && r.fieldsMatch(1, 0), "undo not 1-0") && ok;
        r.ctl.onButton();   // Paused: undo still allowed
        ok = ScoreCheck.check(logger, r.ctl.onUndoGoal() && r.fieldsMatch(0, 0), "undo not 0-0") && ok;
        n = r.rec.count("setSessionFields");
        ok = ScoreCheck.check(logger, !r.ctl.onUndoGoal() && r.rec.count("setSessionFields") == n,
            "undo past empty") && ok;
        return ok;
    }

    // Position (Req 11.3, 11.4): written at start (0 = None) and on change during
    // a Match; a PreMatch change only reaches the next start.
    (:test)
    function matchControllerPositionWrittenAtStartAndOnChange(logger as Test.Logger) as Boolean {
        var r = new ScoreRig(true);
        var ok = true;
        ok = ScoreCheck.check(logger, r.ctl.applyPosition(2) && r.rec.calls.size() == 0,
            "PreMatch position change touched the recorder") && ok;
        ok = ScoreCheck.check(logger, r.ctl.applyPosition(0), "set None failed") && ok;
        r.ctl.onButton();
        ok = ScoreCheck.check(logger, r.rec.position == 0, "start position not 0 (None)") && ok;
        var n = r.rec.count("setSessionFields");
        ok = ScoreCheck.check(logger, r.ctl.applyPosition(3) && r.rec.position == 3, "position 3 not written") && ok;
        ok = ScoreCheck.check(logger, r.rec.count("setSessionFields") == n + 1, "position change not pushed") && ok;
        ok = ScoreCheck.check(logger, !r.ctl.applyPosition(5) && r.rec.position == 3
            && r.rec.count("setSessionFields") == n + 1, "invalid position applied") && ok;
        r.ctl.onGoal(true);
        ok = ScoreCheck.check(logger, r.rec.position == 3 && r.fieldsMatch(1, 0), "goal lost position") && ok;
        r.ctl.onButton();
        r.ctl.onStopTapped();
        r.ctl.onSummaryDone();
        ok = ScoreCheck.check(logger, r.ctl.onSaveChosen() && r.rec.position == 3, "saved position not 3") && ok;
        return ok;
    }

    // Position affects nothing else (Req 11.5): two Matches driven identically,
    // one with Position changes, give the same state, clock, stats, laps, alerts
    // and recorder calls apart from the extra setSessionFields.
    (:test)
    function matchControllerPositionAffectsNothingElse(logger as Test.Logger) as Boolean {
        var a = new ScoreRig(true);
        var b = new ScoreRig(true);
        b.ctl.applyPosition(4);
        var rigs = [a, b] as Array<ScoreRig>;
        for (var i = 0; i < 2; i++) {
            var r = rigs[i];
            r.met.hr = 150;
            r.met.distanceM = 0.0;
            r.ctl.onButton();
            if (i == 1) {
                r.ctl.applyPosition(1);
            }
            r.time.advance(30 * 60000);
            r.met.distanceM = 3000.0;
            r.ctl.tick();
            r.ctl.onButton();   // pause
            if (i == 1) {
                r.ctl.applyPosition(2);
            }
            r.time.advance(16 * 60000);
            r.ctl.tick();       // past 45:00 -> alert
            r.ctl.onEndHalfConfirmed();
        }
        var ok = true;
        ok = ScoreCheck.check(logger, a.ctl.getState() == b.ctl.getState()
            && a.ctl.getPeriod() == b.ctl.getPeriod(), "state differs") && ok;
        ok = ScoreCheck.check(logger, a.ctl.clockMs() == b.ctl.clockMs()
            && a.ctl.stoppageMs() == b.ctl.stoppageMs(), "clock differs") && ok;
        ok = ScoreCheck.check(logger, a.alr.endOfHalfCount == b.alr.endOfHalfCount && a.alr.endOfHalfCount == 1,
            "alerts differ") && ok;
        var pa = a.ctl.periodStats();
        var pb = b.ctl.periodStats();
        ok = ScoreCheck.check(logger, pa.size() == 1 && pb.size() == 1, "stats count differs") && ok;
        if (pa.size() == 1 && pb.size() == 1) {
            ok = ScoreCheck.check(logger, pa[0].playingMs == pb[0].playingMs && pa[0].durationMs == pb[0].durationMs
                && pa[0].distanceM == pb[0].distanceM && pa[0].avgHr == pb[0].avgHr
                && pa[0].maxHr == pb[0].maxHr && pa[0].stoppageMs == pb[0].stoppageMs, "stats differ") && ok;
        }
        ok = ScoreCheck.check(logger, a.ctl.totalPlayingMs() == b.ctl.totalPlayingMs(), "total differs") && ok;
        ok = ScoreCheck.check(logger, a.rec.count("addLap") == b.rec.count("addLap")
            && a.rec.lapPeriod == b.rec.lapPeriod && a.rec.lapStoppageSec == b.rec.lapStoppageSec, "laps differ") && ok;
        ok = ScoreCheck.check(logger, a.rec.calls.size() + 2 == b.rec.calls.size()
            && b.rec.count("setSessionFields") == a.rec.count("setSessionFields") + 2,
            "recorder calls differ beyond position pushes") && ok;
        ok = ScoreCheck.check(logger, a.rec.position == 0 && b.rec.position == 2, "positions wrong") && ok;
        return ok;
    }
}
