// Feature: match-clock-and-labels-fix, Property 6: Elapsed frozen after Stop (C6)
//
// For any Match reaching Paused through a random intent prefix, and for any
// sequence of fake-time advances and ticks after onStopTapped() (including
// onSummaryDone() into SAVE_MENU), summaryElapsedMs() equals the metrics
// elapsed time read at the Stop. After onResumeChosen() it equals the live
// snapshot().elapsedTimeMs again.
// **Validates: Requirements 2.8**
//
// Bug condition exploration: unfixed onStopTapped() does not freeze Elapsed,
// so summaryElapsedMs() keeps growing in Summary(STOPPED) and these tests are
// expected to FAIL there (e.g. Stop at 31:04, 20 s later 31:24).
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed replays with `new Prng(seed)`.
//
// extra-time-and-penalties task 5.12 (Req 2.8, 11.3): about a third of the
// iterations turn Knockout on at kickoff (decided by a separate
// Prng(seed + ElProp.KO_OFFSET), so Knockout-off iterations replay exactly
// as before) and also play FULL_TIME, Extra time, the ET Halves and, in
// Property 7, the Shootout ending in Summary(ENDED_AT_SHOOTOUT).
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module MatchControllerElapsedPropertyTests {
    (:test)
    class ElRig {
        var time as FakeTime;
        var rec as FakeRecorder;
        var ctl as MatchController;
        function initialize(numPeriods as Number, halfLen as Number) {
            time = new FakeTime(1000);
            rec = new FakeRecorder(time);
            var settings = new SettingsModel(new MemoryStore());
            settings.load();
            ctl = new MatchController(rec, new FakeMetrics(rec), new FakeGps(), new FakeAlerts(), time, settings);
            ctl.applyNumPeriods(numPeriods);
            ctl.applyHalfLength(halfLen);
        }
        function wait(ms as Number) as Void {
            time.advance(ms);
            ctl.tick();
        }
    }

    (:test)
    module ElProp {
        const ITERATIONS = 60;
        const PREFIX_STEPS = 12;
        const AFTER_STEPS = 10;
        const SEED = 24000;
        // Knockout decision Prng seed offset (extra-time-and-penalties task
        // 5.12): a separate Prng(seed + KO_OFFSET) picks Knockout on in about
        // a third of iterations, so the main Prng sequence of Knockout-off
        // iterations is unchanged.
        const KO_OFFSET = 500000;
        // Random intent prefix from Pre-Match, ending in PAUSED. Steps: wait,
        // pause/resume, goal, End Half + halftime + kickoff (non-last Periods).
        // With Knockout on, End Half also runs at p == n and p == n + 2
        // (FULL_TIME): Extra time + kickoff (p == n only, random), or End
        // match + Summary done + Resume (FINISHED reopens the Period). A
        // reference mismatch is appended to errs.
        function toPaused(rng as Prng, r as ElRig, ko as Boolean, errs as Array<String>) as String {
            var log = "kickoff";
            r.ctl.onButton();
            for (var i = 0; i < PREFIX_STEPS; i++) {
                var k = rng.intIn(0, 3);
                if (k == 0) {
                    var ms = rng.intIn(0, 120000);
                    r.wait(ms);
                    log += " w" + ms;
                } else if (k == 1) {
                    r.ctl.onButton();
                    r.wait(rng.intIn(0, 30000));
                    r.ctl.onButton();
                    log += " pause/resume";
                } else if (k == 2) {
                    r.ctl.onGoal(rng.bool());
                    log += " goal";
                } else if (r.ctl.getPeriod() < r.ctl.numPeriods()
                        || (ko && r.ctl.getPeriod() == r.ctl.numPeriods() + 1)) {
                    r.ctl.onEndHalfConfirmed();
                    r.wait(rng.intIn(0, 60000));
                    r.ctl.onButton();
                    log += " endHalf/kickoff";
                } else if (ko) {
                    log += fullTime(rng, r, errs);
                }
            }
            if (r.ctl.getState() == MatchState.PLAYING) {
                r.ctl.onButton();
            }
            var pw = rng.intIn(0, 30000);
            r.wait(pw);
            log += " pause w" + pw;
            return log;
        }
        // Knockout on, Playing or Paused at p == n or p == n + 2: End half
        // goes to FULL_TIME with p unchanged; then Extra time (p == n only)
        // to HALFTIME with p unchanged and kickoff to p + 1, or End match to
        // Summary(FINISHED) and Resume back to Playing in Period p.
        function fullTime(rng as Prng, r as ElRig, errs as Array<String>) as String {
            var p = r.ctl.getPeriod();
            var n = r.ctl.numPeriods();
            r.ctl.onEndHalfConfirmed();
            if (r.ctl.getState() != MatchState.FULL_TIME || r.ctl.getPeriod() != p) {
                errs.add("End half at p " + p + " (n " + n + ") gave state " + r.ctl.getState()
                    + " p " + r.ctl.getPeriod() + ", expected FULL_TIME");
                return " endHalf/BAD";
            }
            r.wait(rng.intIn(0, 60000));
            if (p == n && rng.bool()) {
                r.ctl.onExtraTimeChosen();
                if (r.ctl.getState() != MatchState.HALFTIME || r.ctl.getPeriod() != p) {
                    errs.add("Extra time gave state " + r.ctl.getState() + " p " + r.ctl.getPeriod()
                        + ", expected HALFTIME p " + p);
                    return " endHalf/fullTime/et/BAD";
                }
                r.wait(rng.intIn(0, 60000));
                r.ctl.onButton();
                if (r.ctl.getState() != MatchState.PLAYING || r.ctl.getPeriod() != p + 1) {
                    errs.add("ET kickoff gave state " + r.ctl.getState() + " p " + r.ctl.getPeriod()
                        + ", expected PLAYING p " + (p + 1));
                }
                return " endHalf/fullTime/et/kickoff";
            }
            r.ctl.onEndMatchConfirmed();
            if (r.ctl.getState() != MatchState.SUMMARY || r.ctl.endReason() != MatchState.FINISHED) {
                errs.add("End match in FULL_TIME gave state " + r.ctl.getState() + " reason "
                    + r.ctl.endReason() + ", expected SUMMARY FINISHED");
                return " endHalf/fullTime/endMatch/BAD";
            }
            r.ctl.onSummaryDone();
            r.ctl.onResumeChosen();
            if (r.ctl.getState() != MatchState.PLAYING || r.ctl.getPeriod() != p) {
                errs.add("Resume after FULL_TIME End match gave state " + r.ctl.getState() + " p "
                    + r.ctl.getPeriod() + ", expected PLAYING p " + p);
            }
            return " endHalf/fullTime/endMatch/resume";
        }
        function fail(logger as Test.Logger, seed as Number, log as String, msg as String) as Boolean {
            logger.error("Property 6 failed: seed " + seed + " [" + log + "]: " + msg);
            return false;
        }
    }

    // ---- Property 7 (preservation) driver ------------------------------------
    // Every intent below also appends the recorder calls F makes for it (the
    // reference log, from the state diagram / MatchController comments):
    //   kickoff (PreMatch)       create, setSessionFields, start
    //   pause / resume button    stop / start
    //   goal                     setSessionFields
    //   End Half, not last       setLapFields (+ stop if Playing)
    //   End Half, last           (stop if Playing) + setLapFields
    //   Halftime button          setLapFields, addLap, start
    //   End Match, Stop, Summary done, Resume to Halftime: none
    //   Resume to Playing        start
    (:test)
    module ElPres {
        const ITERATIONS_PER_TEST = 30;
        const PREFIX_STEPS = 10;
        const AFTER_STEPS = 8;
        const SEED = 34000;
        const K_FINISHED = 0;
        const K_ENDED_AT_HALFTIME = 1;
        const K_STOPPED = 2;

        function add(exp as Array<String>, names as Array<String>) as Void {
            for (var i = 0; i < names.size(); i++) {
                exp.add(names[i]);
            }
        }
        // summaryElapsedMs() equals the live snapshot (states other than
        // SUMMARY / SAVE_MENU, and after Resume).
        function live(r as ElRig) as Boolean {
            return r.ctl.summaryElapsedMs() == r.ctl.snapshot().elapsedTimeMs;
        }
        function endHalf(r as ElRig, exp as Array<String>) as Void {
            var playing = r.ctl.getState() == MatchState.PLAYING;
            // "Last" order (stop, setLapFields) also for FULL_TIME at p == n
            // and p == n + 2 (Knockout on); the ET Halftime (p == n + 1) uses
            // the Halftime order. Knockout off never has p > n.
            var p = r.ctl.getPeriod();
            var n = r.ctl.numPeriods();
            var last = p >= n && p != n + 1;
            r.ctl.onEndHalfConfirmed();
            if (last) {
                if (playing) {
                    exp.add("stop");
                }
                exp.add("setLapFields");
            } else {
                exp.add("setLapFields");
                if (playing) {
                    exp.add("stop");
                }
            }
        }
        function kickoffNext(r as ElRig, exp as Array<String>) as Void {
            r.ctl.onButton();
            add(exp, ["setLapFields", "addLap", "start"] as Array<String>);
        }
        // One prefix step in Playing, Paused or Halftime (never ends the Match).
        // End Half runs only while Period < maxPeriod, so a prefix for
        // ENDED_AT_HALFTIME (maxPeriod = numPeriods - 1) never reaches the
        // last Period.
        function step(rng as Prng, r as ElRig, exp as Array<String>, maxPeriod as Number) as String {
            var st = r.ctl.getState();
            var k = rng.intIn(0, 3);
            if (k == 0) {
                return "w";
            }
            if (st == MatchState.HALFTIME) {
                kickoffNext(r, exp);
                return "kickoff";
            }
            if (k == 1) {
                r.ctl.onButton();
                exp.add(st == MatchState.PLAYING ? "stop" : "start");
                return st == MatchState.PLAYING ? "pause" : "resume";
            }
            if (k == 2) {
                r.ctl.onGoal(rng.bool());
                exp.add("setSessionFields");
                return "goal";
            }
            if (r.ctl.getPeriod() < maxPeriod) {
                endHalf(r, exp);
                return "endHalf";
            }
            return "w";
        }
        // Ends the Match with the given kind (ENDED_AT_HALFTIME falls back to
        // FINISHED in the last Period outside Halftime). Returns the kind used
        // and, in held[0], the halftime timer at End Match.
        function finish(rng as Prng, r as ElRig, exp as Array<String>, want as Number,
                held as Array<Number>) as Number {
            var kind = want;
            var st = r.ctl.getState();
            if (kind == K_ENDED_AT_HALFTIME && st != MatchState.HALFTIME
                    && r.ctl.getPeriod() >= r.ctl.numPeriods()) {
                kind = K_FINISHED;
            }
            if (kind == K_FINISHED) {
                while (r.ctl.getPeriod() < r.ctl.numPeriods() || r.ctl.getState() == MatchState.HALFTIME) {
                    if (r.ctl.getState() == MatchState.HALFTIME) {
                        kickoffNext(r, exp);
                    } else {
                        endHalf(r, exp);
                    }
                    r.wait(rng.intIn(0, 90000));
                }
                if (r.ctl.getState() == MatchState.PLAYING && rng.bool()) {
                    r.ctl.onButton();
                    exp.add("stop");
                    r.wait(rng.intIn(0, 30000));
                }
                endHalf(r, exp);
            } else if (kind == K_ENDED_AT_HALFTIME) {
                if (st != MatchState.HALFTIME) {
                    endHalf(r, exp);
                }
                r.wait(rng.intIn(0, 300000));
                held[0] = r.ctl.halftimeMs();
                r.ctl.onEndMatchConfirmed();
            } else {
                if (st == MatchState.HALFTIME) {
                    kickoffNext(r, exp);
                    st = MatchState.PLAYING;
                }
                if (st == MatchState.PLAYING) {
                    r.ctl.onButton();
                    exp.add("stop");
                }
                r.ctl.onStopTapped();
            }
            return kind;
        }

        // ---- Knockout on (extra-time-and-penalties task 5.12) ----------------
        // Reference recorder calls added with Knockout At Kickoff on:
        //   kickoff                  create, setSessionFields, setKnockoutFields, start
        //   End half, p == n / n + 2 (stop if Playing) + setLapFields -> FULL_TIME
        //   End half, p == n + 1     setLapFields (+ stop if Playing) -> HALFTIME
        //   Extra time (p == n)      setKnockoutFields -> HALFTIME, p unchanged
        //   End match in FULL_TIME   none -> Summary(FINISHED)
        //   Penalties                none -> SHOOTOUT
        //   Kick / Undo kick         setKnockoutFields (when accepted)
        //   End shootout             setKnockoutFields -> Summary(ENDED_AT_SHOOTOUT)
        //   Resume to SHOOTOUT       none
        const K_ENDED_AT_SHOOTOUT = 3;

        // End half with the expected target state checked: FULL_TIME at
        // p == n or p == n + 2, HALFTIME otherwise; p unchanged.
        function endHalfKo(r as ElRig, exp as Array<String>, errs as Array<String>) as Void {
            var p = r.ctl.getPeriod();
            var n = r.ctl.numPeriods();
            endHalf(r, exp);
            var want = (p == n || p == n + 2) ? MatchState.FULL_TIME : MatchState.HALFTIME;
            if (r.ctl.getState() != want || r.ctl.getPeriod() != p) {
                errs.add("End half at p " + p + " (n " + n + ") gave state " + r.ctl.getState()
                    + " p " + r.ctl.getPeriod() + ", expected " + want);
            }
        }
        // Extra time from FULL_TIME at p == n: ET Break (HALFTIME), p unchanged.
        function extraTime(r as ElRig, exp as Array<String>, errs as Array<String>) as Void {
            var p = r.ctl.getPeriod();
            r.ctl.onExtraTimeChosen();
            exp.add("setKnockoutFields");
            if (r.ctl.getState() != MatchState.HALFTIME || r.ctl.getPeriod() != p) {
                errs.add("Extra time gave state " + r.ctl.getState() + " p " + r.ctl.getPeriod()
                    + ", expected HALFTIME p " + p);
            }
        }
        // Kickoff with the Period checked (p + 1, Playing).
        function kickoffKo(r as ElRig, exp as Array<String>, errs as Array<String>) as Void {
            var p = r.ctl.getPeriod();
            kickoffNext(r, exp);
            if (r.ctl.getState() != MatchState.PLAYING || r.ctl.getPeriod() != p + 1) {
                errs.add("kickoff gave state " + r.ctl.getState() + " p " + r.ctl.getPeriod()
                    + ", expected PLAYING p " + (p + 1));
            }
        }
        // One prefix step with Knockout on. Same moves as step(), plus Extra
        // time in FULL_TIME at p == n. End half runs while p < n + 2, so the
        // prefix never ends the 2nd ET Half (finishKo does).
        function stepKo(rng as Prng, r as ElRig, exp as Array<String>, errs as Array<String>) as String {
            var st = r.ctl.getState();
            var k = rng.intIn(0, 3);
            if (k == 0) {
                return "w";
            }
            if (st == MatchState.HALFTIME) {
                kickoffKo(r, exp, errs);
                return "kickoff";
            }
            if (st == MatchState.FULL_TIME) {
                extraTime(r, exp, errs);
                return "et";
            }
            if (k == 1) {
                r.ctl.onButton();
                exp.add(st == MatchState.PLAYING ? "stop" : "start");
                return st == MatchState.PLAYING ? "pause" : "resume";
            }
            if (k == 2) {
                r.ctl.onGoal(rng.bool());
                exp.add("setSessionFields");
                return "goal";
            }
            if (r.ctl.getPeriod() < r.ctl.numPeriods() + 2) {
                endHalfKo(r, exp, errs);
                return "endHalf";
            }
            return "w";
        }
        // Plays on (kickoffs, End halves, Extra time at random at p == n)
        // until FULL_TIME. Before each End half from Playing, a random pause.
        function toFullTimeKo(rng as Prng, r as ElRig, exp as Array<String>, errs as Array<String>) as Void {
            for (var guard = 0; guard < 20 && errs.size() == 0; guard++) {
                var st = r.ctl.getState();
                if (st == MatchState.FULL_TIME) {
                    if (r.ctl.getPeriod() == r.ctl.numPeriods() && rng.bool()) {
                        extraTime(r, exp, errs);
                    } else {
                        return;
                    }
                } else if (st == MatchState.HALFTIME) {
                    kickoffKo(r, exp, errs);
                } else {
                    if (st == MatchState.PLAYING && rng.bool()) {
                        r.ctl.onButton();
                        exp.add("stop");
                        r.wait(rng.intIn(0, 30000));
                    }
                    endHalfKo(r, exp, errs);
                }
                r.wait(rng.intIn(0, 90000));
            }
            if (errs.size() == 0 && r.ctl.getState() != MatchState.FULL_TIME) {
                errs.add("did not reach FULL_TIME, state " + r.ctl.getState());
            }
        }
        // Ends a Knockout-on Match with the given kind. ENDED_AT_HALFTIME
        // uses Halftime, the ET Break or the ET Halftime; it falls back to
        // FINISHED in the 2nd ET Half. FINISHED is End match in FULL_TIME
        // (after p == n or, via Extra time, p == n + 2). ENDED_AT_SHOOTOUT is
        // Penalties, 0..8 Kicks with random Undo kicks, End shootout; held[1]
        // gets the Kick count at End shootout.
        function finishKo(rng as Prng, r as ElRig, exp as Array<String>, want as Number,
                held as Array<Number>, errs as Array<String>) as Number {
            var kind = want;
            var st = r.ctl.getState();
            var n = r.ctl.numPeriods();
            if (kind == K_ENDED_AT_HALFTIME && st != MatchState.HALFTIME && st != MatchState.FULL_TIME
                    && r.ctl.getPeriod() == n + 2) {
                kind = K_FINISHED;
            }
            if (kind == K_ENDED_AT_HALFTIME) {
                if (st == MatchState.PLAYING || st == MatchState.PAUSED) {
                    endHalfKo(r, exp, errs);
                }
                if (r.ctl.getState() == MatchState.FULL_TIME) {
                    extraTime(r, exp, errs);   // p == n: the prefix never ends p == n + 2
                }
                r.wait(rng.intIn(0, 300000));
                held[0] = r.ctl.halftimeMs();
                r.ctl.onEndMatchConfirmed();
            } else if (kind == K_STOPPED) {
                if (st == MatchState.FULL_TIME) {
                    extraTime(r, exp, errs);
                    st = MatchState.HALFTIME;
                }
                if (st == MatchState.HALFTIME) {
                    kickoffKo(r, exp, errs);
                    st = MatchState.PLAYING;
                }
                if (st == MatchState.PLAYING) {
                    r.ctl.onButton();
                    exp.add("stop");
                }
                r.ctl.onStopTapped();
            } else {
                toFullTimeKo(rng, r, exp, errs);
                if (kind == K_FINISHED) {
                    if (rng.bool()) {
                        r.ctl.onEndMatchConfirmed();
                    } else {
                        r.ctl.onFullTimeEndMatch();
                    }
                } else {
                    r.ctl.onPenaltiesChosen();
                    if (r.ctl.getState() != MatchState.SHOOTOUT) {
                        errs.add("Penalties gave state " + r.ctl.getState() + ", expected SHOOTOUT");
                    }
                    var kicks = 0;
                    var steps = rng.intIn(0, 8);
                    for (var i = 0; i < steps; i++) {
                        if (kicks > 0 && rng.intIn(0, 3) == 0) {
                            if (r.ctl.onUndoKick()) {
                                exp.add("setKnockoutFields");
                                kicks--;
                            } else {
                                errs.add("Undo kick with " + kicks + " Kicks returned false");
                            }
                        } else {
                            r.ctl.onKick(rng.bool(), rng.bool());
                            exp.add("setKnockoutFields");
                            kicks++;
                        }
                        r.wait(rng.intIn(0, 30000));
                    }
                    var sh = r.ctl.shootout();
                    if (sh == null || sh.size() != kicks) {
                        errs.add("Shootout size " + (sh != null ? sh.size() : -1) + ", expected " + kicks);
                    }
                    held[1] = kicks;
                    r.ctl.onEndShootoutConfirmed();
                    exp.add("setKnockoutFields");
                }
            }
            return kind;
        }
        function sameCalls(r as ElRig, exp as Array<String>) as String? {
            var got = r.rec.calls;
            if (got.size() != exp.size()) {
                return "recorder log " + got + " != reference " + exp;
            }
            for (var i = 0; i < got.size(); i++) {
                if (!got[i].equals(exp[i])) {
                    return "recorder call " + i + " " + got[i] + " != reference " + exp[i];
                }
            }
            return null;
        }
        function fail(logger as Test.Logger, seed as Number, log as String, msg as String) as Boolean {
            logger.error("Property 7 failed: seed " + seed + " [" + log + "]: " + msg);
            return false;
        }

        // Runs iterations [from, from + count). Kind cycles FINISHED,
        // ENDED_AT_HALFTIME, STOPPED by iteration.
        function run(logger as Test.Logger, from as Number, count as Number) as Boolean {
            var kinds = [0, 0, 0, 0] as Array<Number>;
            for (var it = from; it < from + count; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var r = new ElRig(rng.intIn(2, 4), rng.intIn(1, 5));
                // Knockout from a separate Prng (task 5.12): Knockout-off
                // iterations draw exactly the main sequence they drew before.
                var koRng = new Prng(seed + ElProp.KO_OFFSET);
                var ko = koRng.intIn(0, 2) == 0;
                if (ko) {
                    r.ctl.applyKnockout(true);
                }
                var errs = [] as Array<String>;
                var exp = [] as Array<String>;
                r.ctl.onButton();
                add(exp, (ko ? ["create", "setSessionFields", "setKnockoutFields", "start"]
                    : ["create", "setSessionFields", "start"]) as Array<String>);
                var log = ko ? "ko kickoff" : "kickoff";
                var want = ko ? koRng.intIn(0, 3) : it % 3;
                var maxPeriod = want == K_ENDED_AT_HALFTIME ? r.ctl.numPeriods() - 1 : r.ctl.numPeriods();
                for (var i = 0; i < PREFIX_STEPS; i++) {
                    log += " " + (ko ? stepKo(rng, r, exp, errs) : step(rng, r, exp, maxPeriod));
                    if (errs.size() > 0) {
                        return fail(logger, seed, log, errs[0]);
                    }
                    var ms = rng.intIn(0, 120000);
                    r.wait(ms);
                    log += " w" + ms;
                    if (!live(r)) {
                        return fail(logger, seed, log, "state " + r.ctl.getState() + " summaryElapsedMs "
                            + r.ctl.summaryElapsedMs() + " != snapshot " + r.ctl.snapshot().elapsedTimeMs);
                    }
                }
                var held = [0, 0] as Array<Number>;
                var kind = ko ? finishKo(rng, r, exp, want, held, errs) : finish(rng, r, exp, want, held);
                if (errs.size() > 0) {
                    return fail(logger, seed, log, errs[0]);
                }
                kinds[kind] = kinds[kind] + 1;
                var atEnd = r.rec.elapsedMs();
                var clockAtEnd = r.ctl.clockMs();
                log += " end kind " + kind + " @" + atEnd;
                var expReason = [MatchState.FINISHED, MatchState.ENDED_AT_HALFTIME, MatchState.STOPPED,
                    MatchState.ENDED_AT_SHOOTOUT] as Array<MatchState.EndReason>;
                if (r.ctl.getState() != MatchState.SUMMARY || r.ctl.endReason() != expReason[kind]) {
                    return fail(logger, seed, log, "after end state " + r.ctl.getState() + " reason "
                        + r.ctl.endReason());
                }
                var after = 0;
                var doneAt = rng.intIn(0, AFTER_STEPS - 1);
                for (var s = 0; s < AFTER_STEPS; s++) {
                    if (s == doneAt) {
                        r.ctl.onSummaryDone();
                        log += " done";
                    }
                    var ms = rng.intIn(1, 60000);
                    r.wait(ms);
                    after += ms;
                    log += " w" + ms;
                    if (kind != K_STOPPED && r.ctl.summaryElapsedMs() != atEnd) {
                        return fail(logger, seed, log, "state " + r.ctl.getState() + " summaryElapsedMs "
                            + r.ctl.summaryElapsedMs() + ", expected frozen " + atEnd);
                    }
                    var expClock = kind == K_STOPPED ? clockAtEnd + after : clockAtEnd;
                    if (r.ctl.clockMs() != expClock) {
                        return fail(logger, seed, log, "clock " + r.ctl.clockMs() + ", expected " + expClock);
                    }
                }
                r.ctl.onResumeChosen();
                log += " resume";
                var clockNow = kind == K_STOPPED ? clockAtEnd + after : clockAtEnd;
                if (kind == K_ENDED_AT_HALFTIME) {
                    if (r.ctl.getState() != MatchState.HALFTIME || r.ctl.halftimeMs() != held[0]) {
                        return fail(logger, seed, log, "Resume gave state " + r.ctl.getState()
                            + " halftime " + r.ctl.halftimeMs() + ", expected HALFTIME " + held[0]);
                    }
                } else if (kind == K_ENDED_AT_SHOOTOUT) {
                    // Back to the Shootout, every Kick kept, no recorder call.
                    var sh = r.ctl.shootout();
                    if (r.ctl.getState() != MatchState.SHOOTOUT || r.ctl.clockMs() != clockAtEnd
                            || sh == null || sh.size() != held[1]) {
                        return fail(logger, seed, log, "Resume gave state " + r.ctl.getState()
                            + " clock " + r.ctl.clockMs() + " kicks " + (sh != null ? sh.size() : -1)
                            + ", expected SHOOTOUT " + clockAtEnd + " / " + held[1]);
                    }
                } else {
                    exp.add("start");
                    if (r.ctl.getState() != MatchState.PLAYING || r.ctl.clockMs() != clockNow) {
                        return fail(logger, seed, log, "Resume gave state " + r.ctl.getState()
                            + " clock " + r.ctl.clockMs() + ", expected PLAYING " + clockNow);
                    }
                }
                var d = rng.intIn(1, 30000);
                r.wait(d);
                log += " w" + d;
                if (kind == K_ENDED_AT_HALFTIME) {
                    if (r.ctl.halftimeMs() != held[0] + d || r.ctl.clockMs() != clockAtEnd) {
                        return fail(logger, seed, log, "halftime " + r.ctl.halftimeMs() + " clock "
                            + r.ctl.clockMs() + ", expected " + (held[0] + d) + " / " + clockAtEnd);
                    }
                } else if (kind == K_ENDED_AT_SHOOTOUT) {
                    if (r.ctl.clockMs() != clockAtEnd) {
                        return fail(logger, seed, log, "Shootout clock " + r.ctl.clockMs() + ", expected held "
                            + clockAtEnd);
                    }
                } else if (r.ctl.clockMs() != clockNow + d) {
                    return fail(logger, seed, log, "clock " + r.ctl.clockMs() + ", expected " + (clockNow + d));
                }
                if (!live(r)) {
                    return fail(logger, seed, log, "after Resume summaryElapsedMs " + r.ctl.summaryElapsedMs()
                        + " != snapshot " + r.ctl.snapshot().elapsedTimeMs);
                }
                var err = sameCalls(r, exp);
                if (err != null) {
                    return fail(logger, seed, log, err);
                }
            }
            if (kinds[K_FINISHED] == 0 || kinds[K_ENDED_AT_HALFTIME] == 0 || kinds[K_STOPPED] == 0) {
                logger.error("Property 7: vacuous run in seeds " + (SEED + from) + ".." + (SEED + from + count - 1)
                    + " (kinds " + kinds + ")");
                return false;
            }
            logger.debug("Property 7 kinds (FINISHED, ENDED_AT_HALFTIME, STOPPED, ENDED_AT_SHOOTOUT): " + kinds);
            return true;
        }
    }

    // Concrete case: Stop at 31:04 (1 864 000 ms), Summary open 20 s.
    (:test)
    function elapsedFrozenAfterStopConcrete(logger as Test.Logger) as Boolean {
        var r = new ElRig(2, 45);
        r.ctl.onButton();          // kickoff
        r.wait(1864000);           // 31:04
        r.ctl.onButton();          // Paused
        r.ctl.onStopTapped();      // Summary(STOPPED)
        var atStop = r.rec.elapsedMs();
        r.wait(20000);
        var got = r.ctl.summaryElapsedMs();
        if (r.ctl.getState() != MatchState.SUMMARY || got != atStop) {
            logger.error("Property 6 failed: Stop at " + atStop + " ms, 20 s later state "
                + r.ctl.getState() + " summaryElapsedMs " + got + ", expected " + atStop);
            return false;
        }
        return true;
    }

    // Random prefixes to Paused, Stop, random time steps through SUMMARY and
    // SAVE_MENU, then Resume.
    (:test)
    function elapsedFrozenAfterStopProperty(logger as Test.Logger) as Boolean {
        var ftIters = 0;
        for (var it = 0; it < ElProp.ITERATIONS; it++) {
            var seed = ElProp.SEED + it;
            var rng = new Prng(seed);
            var r = new ElRig(rng.intIn(2, 4), rng.intIn(1, 5));
            var ko = new Prng(seed + ElProp.KO_OFFSET).intIn(0, 2) == 0;
            if (ko) {
                r.ctl.applyKnockout(true);
            }
            var errs = [] as Array<String>;
            var log = (ko ? "ko " : "") + ElProp.toPaused(rng, r, ko, errs);
            if (errs.size() > 0) {
                return ElProp.fail(logger, seed, log, errs[0]);
            }
            if (r.ctl.getState() != MatchState.PAUSED) {
                return ElProp.fail(logger, seed, log, "prefix ended in state " + r.ctl.getState());
            }
            r.ctl.onStopTapped();
            var atStop = r.rec.elapsedMs();
            log += " stop@" + atStop;
            var doneAt = rng.intIn(0, ElProp.AFTER_STEPS - 1);
            for (var s = 0; s < ElProp.AFTER_STEPS; s++) {
                if (s == doneAt) {
                    r.ctl.onSummaryDone();
                    log += " done";
                }
                var ms = rng.intIn(1, 60000);
                r.wait(ms);
                log += " w" + ms;
                var got = r.ctl.summaryElapsedMs();
                if (got != atStop) {
                    return ElProp.fail(logger, seed, log, "state " + r.ctl.getState()
                        + " summaryElapsedMs " + got + ", expected " + atStop);
                }
            }
            if (log.find("fullTime") != null) {
                ftIters++;
            }
            r.ctl.onResumeChosen();
            r.wait(rng.intIn(1, 10000));
            var live = r.ctl.snapshot().elapsedTimeMs;
            if (r.ctl.getState() != MatchState.PLAYING || r.ctl.summaryElapsedMs() != live) {
                return ElProp.fail(logger, seed, log, "after Resume state " + r.ctl.getState()
                    + " summaryElapsedMs " + r.ctl.summaryElapsedMs() + ", expected live " + live);
            }
        }
        logger.debug("Property 6: iterations through FULL_TIME: " + ftIters);
        return true;
    }

    // ---- Property 7: Preservation - Elapsed for other end reasons and states --
    // Feature: match-clock-and-labels-fix, Property 7: Elapsed for other end
    // reasons and states
    // For random intent sequences: in every state other than SUMMARY /
    // SAVE_MENU summaryElapsedMs() equals snapshot().elapsedTimeMs; after
    // FINISHED or ENDED_AT_HALFTIME it stays at the value read when the match
    // ended through random time steps and onSummaryDone(); Resume returns to
    // Playing (FINISHED, STOPPED) or Halftime (ENDED_AT_HALFTIME) with the
    // Match Clock and halftime timer continuing from their held values; the
    // recorder call log equals the reference. Summary(STOPPED) Elapsed is not
    // asserted here (it changes by design, Property 6).
    // **Validates: Requirements 3.3, 3.4, 3.8**
    // Observed on unfixed code (F): passes.
    (:test)
    function elapsedPreservationSeeds0(logger as Test.Logger) as Boolean {
        return ElPres.run(logger, 0, ElPres.ITERATIONS_PER_TEST);
    }

    (:test)
    function elapsedPreservationSeeds1(logger as Test.Logger) as Boolean {
        return ElPres.run(logger, ElPres.ITERATIONS_PER_TEST, ElPres.ITERATIONS_PER_TEST);
    }
}
