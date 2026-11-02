import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module PrngTests {
    // Example tests for test/Prng.mc (task 2.1): the generator is deterministic
    // for a fixed seed and its bounded helpers stay in range.

    (:test)
    function prngSameSeedSameSequence(logger as Test.Logger) as Boolean {
        var a = new Prng(42);
        var b = new Prng(42);
        for (var i = 0; i < 200; i++) {
            var x = a.next();
            var y = b.next();
            if (x != y) {
                logger.error("seed 42 diverged at step " + i + ": " + x + " vs " + y);
                return false;
            }
        }
        return true;
    }

    (:test)
    function prngKnownFirstValues(logger as Test.Logger) as Boolean {
        // Hand-computed: seed 1 -> (1 * 1103515245 + 12345) mod 2^31 = 1103527590,
        // then (1103527590 * 1103515245 + 12345) mod 2^31 = 377401575.
        var p = new Prng(1);
        var v1 = p.next();
        var v2 = p.next();
        if (v1 != 1103527590 || v2 != 377401575) {
            logger.error("seed 1 gave " + v1 + ", " + v2);
            return false;
        }
        return true;
    }

    (:test)
    function prngDifferentSeedsDiffer(logger as Test.Logger) as Boolean {
        var a = new Prng(1);
        var b = new Prng(2);
        for (var i = 0; i < 10; i++) {
            if (a.next() != b.next()) {
                return true;
            }
        }
        logger.error("seeds 1 and 2 produced identical first 10 values");
        return false;
    }

    (:test)
    function prngNextNonNegative(logger as Test.Logger) as Boolean {
        var seeds = [0, 1, -1, -2147483648, 2147483647, 12345] as Array<Number>;
        for (var s = 0; s < seeds.size(); s++) {
            var p = new Prng(seeds[s]);
            for (var i = 0; i < 200; i++) {
                var v = p.next();
                if (v < 0) {
                    logger.error("seed " + seeds[s] + " step " + i + " gave negative " + v);
                    return false;
                }
            }
        }
        return true;
    }

    (:test)
    function prngIntInWithinBounds(logger as Test.Logger) as Boolean {
        var ranges = [[0, 0], [0, 1], [-5, 5], [1, 40], [-100, -90], [0, 1000000]] as Array<Array<Number>>;
        for (var r = 0; r < ranges.size(); r++) {
            var lo = ranges[r][0];
            var hi = ranges[r][1];
            for (var seed = 0; seed < 20; seed++) {
                var p = new Prng(1000 + seed);
                for (var i = 0; i < 50; i++) {
                    var v = p.intIn(lo, hi);
                    if (v < lo || v > hi) {
                        logger.error("intIn(" + lo + "," + hi + ") seed " + (1000 + seed) + " step " + i + " gave " + v);
                        return false;
                    }
                }
            }
        }
        return true;
    }

    (:test)
    function prngIntInHitsBothEnds(logger as Test.Logger) as Boolean {
        var p = new Prng(7);
        var sawLo = false;
        var sawHi = false;
        for (var i = 0; i < 500; i++) {
            var v = p.intIn(1, 6);
            if (v == 1) { sawLo = true; }
            if (v == 6) { sawHi = true; }
        }
        if (!sawLo || !sawHi) {
            logger.error("intIn(1,6) over 500 draws: sawLo=" + sawLo + " sawHi=" + sawHi);
            return false;
        }
        return true;
    }

    (:test)
    function prngBoolAndPick(logger as Test.Logger) as Boolean {
        var p = new Prng(99);
        var trues = 0;
        for (var i = 0; i < 200; i++) {
            if (p.bool()) { trues++; }
        }
        if (trues == 0 || trues == 200) {
            logger.error("bool() was constant over 200 draws (trues=" + trues + ")");
            return false;
        }
        var items = ["a", "b", "c"] as Array<String>;
        for (var i = 0; i < 100; i++) {
            var x = p.pick(items as Array);
            if (items.indexOf(x) < 0) {
                logger.error("pick returned element not in array at step " + i);
                return false;
            }
        }
        return true;
    }
}
