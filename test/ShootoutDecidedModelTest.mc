// Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
//
// For any Kick counts and results with kh, ka in 0..30, isDecided() equals a
// reference that, when kh <= 5 and ka <= 5, enumerates every outcome of each
// team's remaining Kicks up to 5 and returns true exactly when the same team
// wins strictly in all of them; otherwise it returns true exactly when
// kh == ka and the scores differ. winner() is the leading team when decided
// and NONE otherwise.
// Validates: Requirements 6.8
//
// The reference enumerates the number of extra goals per team (0..remaining)
// rather than the 2^r Kick sequences: the order of the remaining Kicks does
// not change the final score, so this still covers every final outcome.
// Each random iteration builds its own Prng from (base seed + iteration), so
// a failing seed logged here replays exactly with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;
// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module ShootoutDecidedModelTests {
    (:test)
    module ShootoutDecidedModel {
        const ITERATIONS = 100;
        const SPLITS = 4;
        const MAX_SEQ = 62;
        const SEED = 7000;
        // Reference winner: HOME or AWAY when decided, NONE otherwise.
        function refWinner(kh as Number, ka as Number, sh as Number, sa as Number) as Number {
            if (kh <= 5 && ka <= 5) {
                var homeAll = true;
                var awayAll = true;
                for (var eh = 0; eh <= 5 - kh; eh++) {
                    for (var ea = 0; ea <= 5 - ka; ea++) {
                        var h = sh + eh;
                        var a = sa + ea;
                        if (!(h > a)) {
                            homeAll = false;
                        }
                        if (!(a > h)) {
                            awayAll = false;
                        }
                    }
                }
                if (homeAll) {
                    return Shootout.HOME;
                }
                if (awayAll) {
                    return Shootout.AWAY;
                }
                return Shootout.NONE;
            }
            if (kh == ka && sh != sa) {
                return sh > sa ? Shootout.HOME : Shootout.AWAY;
            }
            return Shootout.NONE;
        }
        // Compares the Shootout against the reference model for (kh, ka, sh, sa).
        function check(s as Shootout, kh as Number, ka as Number, sh as Number, sa as Number) as String? {
            if (s.kicks(true) != kh || s.kicks(false) != ka || s.score(true) != sh || s.score(false) != sa) {
                return "counters " + s.kicks(true) + "/" + s.kicks(false) + " " + s.score(true) + "-"
                    + s.score(false) + " != " + kh + "/" + ka + " " + sh + "-" + sa;
            }
            var w = refWinner(kh, ka, sh, sa);
            var decided = w != Shootout.NONE;
            if (s.isDecided() != decided) {
                return "kh " + kh + " ka " + ka + " " + sh + "-" + sa + ": isDecided " + s.isDecided()
                    + " != " + decided;
            }
            if (s.winner() != w) {
                return "kh " + kh + " ka " + ka + " " + sh + "-" + sa + ": winner " + s.winner() + " != " + w;
            }
            return null;
        }
        // Builds a Shootout from kh home Kicks (sh scored) and ka away Kicks (sa scored).
        function build(kh as Number, ka as Number, sh as Number, sa as Number) as Shootout {
            var s = new Shootout();
            for (var i = 0; i < kh; i++) {
                s.add(true, i < sh);
            }
            for (var i = 0; i < ka; i++) {
                s.add(false, i < sa);
            }
            return s;
        }
        // Every state with kh in khLo..khHi, ka in 0..5, sh <= kh, sa <= ka.
        function exhaustive(logger as Test.Logger, khLo as Number, khHi as Number) as Boolean {
            for (var kh = khLo; kh <= khHi; kh++) {
                for (var ka = 0; ka <= 5; ka++) {
                    for (var sh = 0; sh <= kh; sh++) {
                        for (var sa = 0; sa <= ka; sa++) {
                            var err = check(build(kh, ka, sh, sa), kh, ka, sh, sa);
                            if (err != null) {
                                logger.error("Property 7 failed (exhaustive): " + err);
                                return false;
                            }
                        }
                    }
                }
            }
            return true;
        }
        // Random Kick sequences for iterations part*N/SPLITS .. (part+1)*N/SPLITS - 1.
        // Teams mostly alternate so sudden death with equal counts is common;
        // sequences up to 62 Kicks reach the 30-Kick cap. Checked after every add.
        function random(logger as Test.Logger, part as Number) as Boolean {
            var per = ITERATIONS / SPLITS;
            for (var it = part * per; it < (part + 1) * per; it++) {
                var seed = SEED + it;
                var rng = new Prng(seed);
                var s = new Shootout();
                var kh = 0;
                var ka = 0;
                var sh = 0;
                var sa = 0;
                var pScore = rng.intIn(20, 90);
                var home = rng.bool();
                var n = rng.intIn(0, MAX_SEQ);
                for (var step = 0; step < n; step++) {
                    if (rng.intIn(0, 99) < 20) {
                        home = rng.bool();
                    }
                    var scored = rng.intIn(0, 99) < pScore;
                    var ok = s.add(home, scored);
                    var cap = home ? kh >= Shootout.MAX_KICKS : ka >= Shootout.MAX_KICKS;
                    if (ok == cap) {
                        logger.error("Property 7 failed: seed " + seed + ", step " + step + ": add returned " + ok
                            + " at cap " + cap);
                        return false;
                    }
                    if (ok) {
                        if (home) {
                            kh += 1;
                            sh += scored ? 1 : 0;
                        } else {
                            ka += 1;
                            sa += scored ? 1 : 0;
                        }
                    }
                    var err = check(s, kh, ka, sh, sa);
                    if (err != null) {
                        logger.error("Property 7 failed: seed " + seed + ", step " + step + ": " + err);
                        return false;
                    }
                    home = !home;
                }
            }
            return true;
        }
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedExhaustiveLow(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.exhaustive(logger, 0, 2);
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedExhaustiveHigh(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.exhaustive(logger, 3, 5);
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedRandom0(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.random(logger, 0);
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedRandom1(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.random(logger, 1);
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedRandom2(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.random(logger, 2);
    }

    // Feature: extra-time-and-penalties, Property 7: Decided rule matches the reference model
    (:test)
    function shootoutDecidedRandom3(logger as Test.Logger) as Boolean {
        return ShootoutDecidedModel.random(logger, 3);
    }

    // Examples: 3-0 after 3 each decided; 4-3 after 5 each decided; 5-5 then
    // 6-5 after 6 each decided; 6-5 with 6 home and 5 away Kicks not decided.
    (:test)
    function shootoutDecidedExamples(logger as Test.Logger) as Boolean {
        var s = ShootoutDecidedModel.build(3, 3, 3, 0);
        if (!s.isDecided() || s.winner() != Shootout.HOME) {
            logger.error("3-0 after 3 each should be decided for HOME");
            return false;
        }
        s = ShootoutDecidedModel.build(5, 5, 4, 3);
        if (!s.isDecided() || s.winner() != Shootout.HOME) {
            logger.error("4-3 after 5 each should be decided for HOME");
            return false;
        }
        // 5-5 after 5 each (not decided), then home scores, away misses: 6-5 after 6 each.
        s = ShootoutDecidedModel.build(5, 5, 5, 5);
        if (s.isDecided() || s.winner() != Shootout.NONE) {
            logger.error("5-5 after 5 each should not be decided");
            return false;
        }
        s.add(true, true);
        if (s.isDecided()) {
            logger.error("6-5 with 6 home and 5 away Kicks should not be decided");
            return false;
        }
        s.add(false, false);
        if (!s.isDecided() || s.winner() != Shootout.HOME) {
            logger.error("6-5 after 6 each should be decided for HOME");
            return false;
        }
        return true;
    }
}
