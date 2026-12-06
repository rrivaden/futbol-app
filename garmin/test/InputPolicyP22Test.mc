// Feature: futbol-activity-tracker, Property 22: Lock gating
//
// For any sequence of taps and swipes while `locked` is true, controller state,
// score and page index are unchanged. For any Physical Button press while
// locked in Playing or Paused, the transition is the same as unlocked.
// Validates: Requirements 2.9, 7.4, 7.7
//
// Expectations come from design.md ("Lock", "Views and delegates", state
// diagram), not from InputPolicy's code:
//   - while locked, taps, swipes and back (swipe right / KEY_ESC) are consumed
//     without acting, in every state;
//   - the Physical Button still calls onButton(): Playing -> Paused,
//     Paused -> Playing, Halftime -> Playing with Period + 1; once the half
//     is due in Playing it opens the "Half time?" prompt (Req 7.7) whether
//     locked or not, and the dispatcher picks Pause;
//   - hold is the deliberate unlock (Req 7.5), so it is not part of the
//     sequence.
//
// Part 1 (policy): for random (state, page, x, y, w, h, scoreOn, dir,
// pageCount), locked = true gives onTap NONE, onSwipe the same page and onBack
// consumed.
//
// Part 2 (controller, twins): each iteration starts a Match on twin rigs A and
// B with the same random unlocked prefix (score on/off, goals, pauses, End
// Half into Halftime), so both end in Playing, Paused or Halftime with the
// same page. A is then locked; B stays unlocked. A gets a random sequence of
// buttons, taps, swipes, back presses, time steps and raw tap intents (direct
// onResumeTapped / onStopTapped / onGoal calls that bypass the policy). Every
// UI input goes through a small dispatcher that mimics MatchInputDelegate:
// InputPolicy result -> controller call (Paused quadrants: top-left RESUME,
// top-right STOP, bottom half END_HALF -> confirmed End Half). B gets only the buttons and time
// steps. After every step A must equal B in state, Period, end reason, clock,
// score, alerts, GPS, recorder status and the full recorder call log, A's page
// must equal B's (never swiped), A must stay locked, and both must match a
// reference model of the button transitions.
//
// Each iteration builds its own Prng from (base seed + iteration), so a failing
// seed logged here replays exactly. Iterations are split by seed range across
// several (:test) functions to stay under the simulator watchdog.
import Toybox.Lang;
import Toybox.Test;

// Everything lives in one module so the file adds a single member to the
// globals module (the device limit is 253).
(:test)
module P22Prop {
    const POLICY_ITERATIONS = 300;
    const ITERATIONS_PER_TEST = 25;
    const STEPS = 40;
    const SEED = 220000;

    // Controller wired to fakes, plus the per-view UI state the delegate keeps
    // (page index, reminder dismissed).
    class Rig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var met as FakeMetrics;
        var gps as FakeGps;
        var alr as FakeAlerts;
        var settings as SettingsModel;
        var ctl as MatchController;
        var page as Number = 0;
        var prompts as Number = 0;   // "Half time?" prompts opened by button()
        var reminderDismissed as Boolean = false;
        var exited as Boolean = false;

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

        // Pages of the screen shown in the current state (design: two Data
        // Pages in Playing, one screen in Paused/Halftime, 1 + n Summary pages).
        function pageCount() as Number {
            var s = ctl.getState();
            if (s == MatchState.PLAYING) {
                return 2;
            }
            if (s == MatchState.SUMMARY) {
                return 1 + ctl.periodStats().size();
            }
            return 1;
        }

        // ---- Dispatcher (what MatchInputDelegate will do) --------------------

        // Once the half is due the delegate opens the "Half time?" prompt,
        // locked or not (Req 7.7); the dispatcher counts it and picks Pause,
        // which runs onButton() like a plain press.
        function button() as Void {
            if (ctl.endHalfDue()) {
                prompts += 1;
            }
            ctl.onButton();
        }

        function tap(x as Number, y as Number, w as Number, h as Number) as Void {
            var a = InputPolicy.onTap(ctl.getState(), ctl.isLocked(), page, x, y, w, h,
                ctl.scoreEnabled());
            switch (a) {
                case InputPolicy.RESUME:
                    ctl.onResumeTapped();
                    break;
                case InputPolicy.STOP:
                    ctl.onStopTapped();
                    break;
                case InputPolicy.GOAL_HOME:
                    ctl.onGoal(true);
                    break;
                case InputPolicy.GOAL_AWAY:
                    ctl.onGoal(false);
                    break;
                case InputPolicy.DISMISS_REMINDER:
                    reminderDismissed = true;
                    break;
                case InputPolicy.END_HALF:
                    // Paused bottom half: the delegate asks for confirmation;
                    // the dispatcher answers Yes (the confirmed End Half
                    // intent). Never reached while locked.
                    ctl.onEndHalfConfirmed();
                    break;
            }
        }

        function swipe(dir as Number) as Void {
            if (dir == InputPolicy.SWIPE_RIGHT) {
                back();
                return;
            }
            page = InputPolicy.onSwipe(ctl.isLocked(), dir, page, pageCount());
        }

        // Not consumed: the screen's own back behaviour (PreMatch exits the
        // app, Summary leaves to the Save menu).
        function back() as Void {
            if (InputPolicy.onBack(ctl.isLocked(), ctl.getState())) {
                return;
            }
            var s = ctl.getState();
            if (s == MatchState.SUMMARY) {
                ctl.onSummaryDone();
            } else if (s == MatchState.PRE_MATCH) {
                exited = true;
                ctl.onAppExit();
            }
        }

        function advance(ms as Number) as Void {
            time.advance(ms);
            ctl.tick();
        }
    }

    // Reference model of the button transitions (design state diagram).
    class Model {
        var state as MatchState.Id = MatchState.PLAYING;
        var period as Number = 1;

        function initialize() {
        }

        function button() as Void {
            if (state == MatchState.PLAYING) {
                state = MatchState.PAUSED;
            } else if (state == MatchState.PAUSED) {
                state = MatchState.PLAYING;
            } else if (state == MatchState.HALFTIME) {
                state = MatchState.PLAYING;
                period += 1;
            }
        }
    }

    function fail(logger as Test.Logger, seed as Number, step as Number, op as String,
                  msg as String) as Boolean {
        logger.error("Property 22 failed: seed " + seed + ", step " + step + " (" + op + "): " + msg);
        return false;
    }

    // ---- Part 1: policy ------------------------------------------------------

    function runPolicy(logger as Test.Logger) as Boolean {
        var states = [MatchState.PRE_MATCH, MatchState.PLAYING, MatchState.PAUSED,
            MatchState.HALFTIME, MatchState.SUMMARY, MatchState.SAVE_MENU] as Array<MatchState.Id>;
        for (var it = 0; it < POLICY_ITERATIONS; it++) {
            var seed = SEED + 900000 + it;
            var rng = new Prng(seed);
            var st = states[rng.intIn(0, states.size() - 1)];
            var w = rng.intIn(1, 400);
            var h = rng.intIn(1, 400);
            var x = rng.intIn(-20, w + 20);
            var y = rng.intIn(-20, h + 20);
            var pageCount = rng.intIn(0, 6);
            var page = rng.intIn(0, pageCount + 1);
            var scoreOn = rng.bool();
            var dir = rng.intIn(0, 5);
            var a = InputPolicy.onTap(st, true, page, x, y, w, h, scoreOn);
            if (a != InputPolicy.NONE) {
                return fail(logger, seed, 1, "tap state " + st + " (" + x + "," + y + ") " + w + "x" + h
                    + " page " + page + " score " + scoreOn, "locked tap gave action " + a);
            }
            var p = InputPolicy.onSwipe(true, dir, page, pageCount);
            if (p != page) {
                return fail(logger, seed, 1, "swipe dir " + dir + " page " + page + "/" + pageCount,
                    "locked swipe changed page to " + p);
            }
            if (!InputPolicy.onBack(true, st)) {
                return fail(logger, seed, 1, "back state " + st, "locked back not consumed");
            }
        }
        return true;
    }

    // ---- Part 2: controller twins --------------------------------------------

    // A (locked, full sequence) against B (unlocked, buttons and time only).
    function compare(a as Rig, b as Rig, m as Model) as String? {
        var ca = a.ctl;
        var cb = b.ctl;
        if (ca.getState() != m.state || ca.getPeriod() != m.period) {
            return "A state/period " + ca.getState() + "/" + ca.getPeriod() + " != model "
                + m.state + "/" + m.period;
        }
        if (cb.getState() != m.state || cb.getPeriod() != m.period) {
            return "B state/period " + cb.getState() + "/" + cb.getPeriod() + " != model "
                + m.state + "/" + m.period;
        }
        if (a.prompts != b.prompts || ca.endHalfDue() != cb.endHalfDue()) {
            return "button prompt differs: A " + a.prompts + "/" + ca.endHalfDue() + " B " + b.prompts
                + "/" + cb.endHalfDue();
        }
        if (!ca.isLocked()) {
            return "A unlocked without a hold";
        }
        if (ca.endReason() != cb.endReason()) {
            return "endReason differs";
        }
        if (ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs()
                || ca.halftimeMs() != cb.halftimeMs()) {
            return "clock differs: A " + ca.clockMs() + " B " + cb.clockMs();
        }
        if (ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore()
                || ca.scoreEnabled() != cb.scoreEnabled()) {
            return "score differs: A " + ca.homeScore() + "-" + ca.awayScore() + " B "
                + cb.homeScore() + "-" + cb.awayScore();
        }
        if (a.page != b.page) {
            return "page " + a.page + " != " + b.page;
        }
        if (a.reminderDismissed || a.exited) {
            return "reminder dismissed / app exited";
        }
        if (a.alr.endOfHalfCount != b.alr.endOfHalfCount || a.alr.goalTickCount != b.alr.goalTickCount) {
            return "alerts differ";
        }
        if (a.gps.enabled != b.gps.enabled || a.gps.enableCalls != b.gps.enableCalls
                || a.gps.disableCalls != b.gps.disableCalls) {
            return "GPS differs";
        }
        var ra = a.rec;
        var rb = b.rec;
        if (ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved
                || ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs()) {
            return "recorder status differs";
        }
        if (ra.calls.size() != rb.calls.size()) {
            return "recorder call count A " + ra.calls.size() + " B " + rb.calls.size();
        }
        for (var i = 0; i < ra.calls.size(); i++) {
            if (!ra.calls[i].equals(rb.calls[i])) {
                return "recorder call " + i + " differs: A " + ra.calls[i] + " B " + rb.calls[i];
            }
        }
        return null;
    }

    // Same unlocked prefix on both rigs; ends in Playing, Paused or Halftime.
    function prefix(rng as Prng, a as Rig, b as Rig, m as Model) as Void {
        var rigs = [a, b] as Array<Rig>;
        var scoreOn = rng.intIn(0, 3) != 0;
        for (var i = 0; i < 2; i++) {
            rigs[i].ctl.applyScoreEnabled(scoreOn);
            rigs[i].button();   // kickoff
            rigs[i].ctl.applyNumPeriods(4);
        }
        var n = rng.intIn(0, 8);
        for (var k = 0; k < n; k++) {
            var op = rng.intIn(0, 4);
            var ms = rng.intIn(0, 120000);
            var home = rng.bool();
            for (var i = 0; i < 2; i++) {
                var c = rigs[i].ctl;
                if (op == 0) {
                    c.onGoal(home);
                } else if (op == 1) {
                    c.onButton();
                } else if (op == 2 && c.getState() != MatchState.HALFTIME && c.getPeriod() < 4) {
                    c.onEndHalfConfirmed();
                } else {
                    rigs[i].advance(ms);
                }
            }
            if (op == 1) {
                m.button();
            } else if (op == 2 && m.state != MatchState.HALFTIME && m.period < 4) {
                m.state = MatchState.HALFTIME;
            }
        }
        var startPage = rng.intIn(0, a.pageCount() - 1);
        a.page = startPage;
        b.page = startPage;
    }

    // One locked-phase step. Returns the op label.
    function step(rng as Prng, a as Rig, b as Rig, m as Model, counts as Array<Number>) as String {
        var k = rng.intIn(0, 19);
        if (k < 4) {
            a.button();
            b.button();
            m.button();
            counts[0] = counts[0] + 1;
            return "button";
        } else if (k < 10) {
            var w = rng.intIn(200, 280);
            var h = rng.intIn(200, 280);
            var x = rng.intIn(0, w - 1);
            var y = rng.intIn(0, h - 1);
            var st = a.ctl.getState();
            var unlocked = InputPolicy.onTap(st, false, a.page, x, y, w, h, a.ctl.scoreEnabled());
            if (unlocked != InputPolicy.NONE) {
                counts[1] = counts[1] + 1;   // the same tap would have acted while unlocked
            }
            a.tap(x, y, w, h);
            return "tap (" + x + "," + y + ") " + w + "x" + h + " page " + a.page + " state " + st;
        } else if (k < 14) {
            var dir = rng.intIn(0, 3);
            if ((dir == InputPolicy.SWIPE_UP || dir == InputPolicy.SWIPE_DOWN) && a.pageCount() > 1) {
                counts[2] = counts[2] + 1;
            }
            a.swipe(dir);
            return "swipe " + dir;
        } else if (k < 15) {
            a.back();
            return "back";
        } else if (k < 17) {
            var r = rng.intIn(0, 3);
            if (r == 0) {
                a.ctl.onResumeTapped();
            } else if (r == 1) {
                a.ctl.onStopTapped();
            } else {
                a.ctl.onGoal(r == 2);
            }
            counts[3] = counts[3] + 1;
            return "raw tap intent " + r;
        }
        var ms = rng.intIn(0, 3) == 0 ? rng.intIn(0, 1000) : rng.intIn(0, 30 * 60000);
        a.advance(ms);
        b.advance(ms);
        return "advance " + ms;
    }

    // Runs iterations [from, from + count) of the controller part.
    function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
        // buttons, acting taps, page-changing swipes, raw tap intents
        var counts = [0, 0, 0, 0] as Array<Number>;
        var startStates = [0, 0, 0] as Array<Number>;   // Playing, Paused, Halftime
        for (var it = from; it < from + count; it++) {
            var seed = SEED + it;
            var rng = new Prng(seed);
            var t0 = rng.intIn(0, 1000000);
            var a = new Rig(t0);
            var b = new Rig(t0);
            var m = new Model();
            prefix(rng, a, b, m);
            var s0 = a.ctl.getState();
            if (s0 == MatchState.PLAYING) {
                startStates[0] = startStates[0] + 1;
            } else if (s0 == MatchState.PAUSED) {
                startStates[1] = startStates[1] + 1;
            } else if (s0 == MatchState.HALFTIME) {
                startStates[2] = startStates[2] + 1;
            }
            a.ctl.setLocked(true);
            var err = compare(a, b, m);
            if (err != null) {
                return fail(logger, seed, 0, "prefix + lock", err);
            }
            for (var s = 1; s <= STEPS; s++) {
                var op = step(rng, a, b, m, counts);
                err = compare(a, b, m);
                if (err != null) {
                    return fail(logger, seed, s, op, err);
                }
            }
        }
        if (counts[0] == 0 || counts[1] == 0 || counts[2] == 0 || counts[3] == 0
                || startStates[0] == 0 || startStates[1] == 0) {
            logger.error("Property 22: vacuous run in seeds " + (SEED + from) + ".." + (SEED + from + count - 1)
                + " (buttons " + counts[0] + ", acting taps " + counts[1] + ", swipes " + counts[2]
                + ", raw intents " + counts[3] + ", starts " + startStates + ")");
            return false;
        }
        logger.debug("Property 22: buttons " + counts[0] + ", acting taps " + counts[1] + ", swipes "
            + counts[2] + ", raw intents " + counts[3] + ", start states " + startStates);
        return true;
    }

    (:test)
    function inputPolicyP22LockGatingPolicy(logger as Test.Logger) as Boolean {
        return runPolicy(logger);
    }

    (:test)
    function inputPolicyP22LockGatingSeeds0(logger as Test.Logger) as Boolean {
        return run(logger, 0, ITERATIONS_PER_TEST);
    }

    (:test)
    function inputPolicyP22LockGatingSeeds1(logger as Test.Logger) as Boolean {
        return run(logger, ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    (:test)
    function inputPolicyP22LockGatingSeeds2(logger as Test.Logger) as Boolean {
        return run(logger, 2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }

    (:test)
    function inputPolicyP22LockGatingSeeds3(logger as Test.Logger) as Boolean {
        return run(logger, 3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST);
    }
}
