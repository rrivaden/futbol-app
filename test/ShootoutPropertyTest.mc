// Feature: extra-time-and-penalties, Property 5: Kick then undo restores the Shootout
// Feature: extra-time-and-penalties, Property 6: Shootout invariants
//
// Property 5: for any Kick sequence (random team and result, length 0..70 so
// caps are reached) and any further Kick that is accepted, undo() restores
// kicks, score and kickAt for both teams. undo() on an empty Shootout returns
// false and changes nothing.
// Validates: Requirements 5.5, 5.6, 5.12
//
// Property 6: for any Kick sequence in any team order with random undo()
// calls mixed in, after every step the counters equal the counts over a
// reference list kept by the test, kickAt matches the reference for every
// index, score <= kicks <= 30 per team, size() == kicks(true) + kicks(false),
// add returns false exactly when the team already had 30 Kicks, and undo
// returns false exactly when the reference list is empty.
// Validates: Requirements 5.5, 5.6, 5.7, 5.8, 5.12, 5.13
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed logged here replays exactly with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module ShootoutPropertyTests {
    (:test)
    module ShootoutProps {
        const ITERATIONS = 100;
        const P6_SPLITS = 10;
        const MAX_SEQ = 70;
        const SEED_P5 = 5000;
        const SEED_P6 = 6000;

        // Per-team snapshot read from the Shootout: [kicks, score, kickAt 0..kicks].
        function snapshot(s as Shootout, home as Boolean) as Array<Number> {
            var k = s.kicks(home);
            var out = [k, s.score(home)] as Array<Number>;
            for (var i = 0; i <= k; i++) {
                out.add(s.kickAt(home, i) ? 1 : 0);
            }
            return out;
        }

        // Index of the first difference between two snapshots, or -1.
        function diff(a as Array<Number>, b as Array<Number>) as Number {
            if (a.size() != b.size()) {
                return 0;
            }
            for (var i = 0; i < a.size(); i++) {
                if (a[i] != b[i]) {
                    return i;
                }
            }
            return -1;
        }

        // Property 5 over all ITERATIONS: random prefix, then one more Kick,
        // then undo when that Kick was accepted.
        function undoRestores(logger as Test.Logger) as Boolean {
            for (var it = 0; it < ITERATIONS; it++) {
                var seed = SEED_P5 + it;
                var rng = new Prng(seed);
                var s = new Shootout();
                var pHome = rng.intIn(10, 90);
                var n = rng.intIn(0, MAX_SEQ);
                for (var step = 0; step < n; step++) {
                    s.add(rng.intIn(0, 99) < pHome, rng.bool());
                }
                var beforeH = snapshot(s, true);
                var beforeA = snapshot(s, false);
                var beforeSize = s.size();
                var home = rng.bool();
                var full = s.kicks(home) >= Shootout.MAX_KICKS;
                var ok = s.add(home, rng.bool());
                if (ok == full) {
                    logger.error("Property 5 failed: seed " + seed + ": add returned " + ok + " at cap " + full);
                    return false;
                }
                if (ok && !s.undo()) {
                    logger.error("Property 5 failed: seed " + seed + ": undo returned false after an accepted Kick");
                    return false;
                }
                var dh = diff(beforeH, snapshot(s, true));
                var da = diff(beforeA, snapshot(s, false));
                if (dh >= 0 || da >= 0 || s.size() != beforeSize) {
                    logger.error("Property 5 failed: seed " + seed + ", n " + n + ": state not restored (home diff "
                        + dh + ", away diff " + da + ", size " + s.size() + " != " + beforeSize + ")");
                    return false;
                }
            }
            return true;
        }

        // Compares the Shootout against the per-team reference lists.
        function check(s as Shootout, refH as Array<Boolean>, refA as Array<Boolean>) as String? {
            for (var t = 0; t < 2; t++) {
                var home = t == 0;
                var ref = home ? refH : refA;
                var scored = 0;
                for (var i = 0; i < ref.size(); i++) {
                    if (ref[i]) {
                        scored += 1;
                    }
                }
                var k = s.kicks(home);
                var sc = s.score(home);
                if (k != ref.size() || sc != scored) {
                    return "team " + t + ": kicks/score " + k + "/" + sc + " != " + ref.size() + "/" + scored;
                }
                if (sc > k || k > Shootout.MAX_KICKS) {
                    return "team " + t + ": score " + sc + " kicks " + k + " out of bounds";
                }
                for (var i = 0; i < ref.size(); i++) {
                    if (s.kickAt(home, i) != ref[i]) {
                        return "team " + t + ": kickAt(" + i + ") != " + ref[i];
                    }
                }
                if (s.kickAt(home, ref.size())) {
                    return "team " + t + ": kickAt past end is true";
                }
            }
            if (s.size() != s.kicks(true) + s.kicks(false)) {
                return "size " + s.size() + " != " + s.kicks(true) + " + " + s.kicks(false);
            }
            return null;
        }

        // Property 6 for iterations part*N/P6_SPLITS .. (part+1)*N/P6_SPLITS - 1.
        function invariants(logger as Test.Logger, part as Number) as Boolean {
            var per = ITERATIONS / P6_SPLITS;
            for (var it = part * per; it < (part + 1) * per; it++) {
                var seed = SEED_P6 + it;
                var rng = new Prng(seed);
                var s = new Shootout();
                var refH = [] as Array<Boolean>;
                var refA = [] as Array<Boolean>;
                var order = [] as Array<Boolean>;   // team of each accepted Kick, in Kick order
                var pHome = rng.intIn(10, 90);
                var pUndo = rng.intIn(0, 15);
                var n = rng.intIn(0, MAX_SEQ);
                for (var step = 0; step < n; step++) {
                    if (rng.intIn(0, 99) < pUndo) {
                        var undone = s.undo();
                        var expected = order.size() > 0;
                        if (undone != expected) {
                            logger.error("Property 6 failed: seed " + seed + ", step " + step + ": undo returned " + undone);
                            return false;
                        }
                        if (expected) {
                            var last = order[order.size() - 1];
                            order = order.slice(0, order.size() - 1);
                            if (last) {
                                refH = refH.slice(0, refH.size() - 1);
                            } else {
                                refA = refA.slice(0, refA.size() - 1);
                            }
                        }
                    } else {
                        var home = rng.intIn(0, 99) < pHome;
                        var scored = rng.bool();
                        var ok = s.add(home, scored);
                        var ref = home ? refH : refA;
                        var full = ref.size() >= Shootout.MAX_KICKS;
                        if (ok == full) {
                            logger.error("Property 6 failed: seed " + seed + ", step " + step + ": add returned " + ok
                                + " at cap " + full);
                            return false;
                        }
                        if (ok) {
                            ref.add(scored);
                            order.add(home);
                        }
                    }
                    var err = check(s, refH, refA);
                    if (err != null) {
                        logger.error("Property 6 failed: seed " + seed + ", step " + step + ": " + err);
                        return false;
                    }
                }
            }
            return true;
        }
    }

    // Feature: extra-time-and-penalties, Property 5: Kick then undo restores the Shootout
    (:test)
    function shootoutUndoRestores(logger as Test.Logger) as Boolean {
        return ShootoutProps.undoRestores(logger);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants0(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 0);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants1(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 1);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants2(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 2);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants3(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 3);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants4(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 4);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants5(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 5);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants6(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 6);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants7(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 7);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants8(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 8);
    }

    // Feature: extra-time-and-penalties, Property 6: Shootout invariants
    (:test)
    function shootoutInvariants9(logger as Test.Logger) as Boolean {
        return ShootoutProps.invariants(logger, 9);
    }

    // Examples: undo() on an empty Shootout returns false and changes nothing;
    // the 31st Kick for a team is ignored and the other team can still kick.
    (:test)
    function shootoutExamples(logger as Test.Logger) as Boolean {
        var s = new Shootout();
        if (s.undo() || s.size() != 0 || s.kicks(true) != 0 || s.kicks(false) != 0) {
            logger.error("undo on an empty Shootout should return false and change nothing");
            return false;
        }
        for (var i = 0; i < Shootout.MAX_KICKS; i++) {
            if (!s.add(true, true)) {
                logger.error("home Kick " + (i + 1) + " should be accepted");
                return false;
            }
        }
        if (s.add(true, false) || s.kicks(true) != 30 || s.score(true) != 30 || s.size() != 30) {
            logger.error("31st home Kick should be ignored");
            return false;
        }
        if (!s.add(false, false) || s.kicks(false) != 1 || s.size() != 31) {
            logger.error("away Kick after the home cap should be accepted");
            return false;
        }
        return true;
    }
}
