// Feature: futbol-activity-tracker, Property 18: Time formatting
// For any ms >= 0, Format.mmss(ms) matches ^\d{2,}:[0-5]\d$, and parsing it
// back gives floor(ms/1000) seconds. Format.plusMmss(ms) is "+" + mmss(ms),
// and Format.mmss(null) is "--".
// **Validates: Requirements 2.4, 3.6, 4.3**
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FormatPropertyTests {
    (:test)
    module FormatProp {
        const STEPS_PER_SEED = 60;

        // Draws ms >= 0 from a mix of ranges: sub-minute, match-length, full Number range.
        function genMs(rng as Prng) as Number {
            var bucket = rng.intIn(0, 3);
            if (bucket == 0) {
                return rng.intIn(0, 60999);
            } else if (bucket == 1) {
                return rng.intIn(0, 7200000);
            } else if (bucket == 2) {
                return rng.intIn(0, 10800000);
            }
            return rng.next(); // [0, 2^31 - 1]
        }

        function isDigit(c as Char) as Boolean {
            return c >= '0' && c <= '9';
        }

        // Returns parsed total seconds if s matches ^\d{2,}:[0-5]\d$, else null.
        function parseMmss(s as String) as Number? {
            var chars = s.toCharArray();
            var n = chars.size();
            if (n < 5 || chars[n - 3] != ':') {
                return null;
            }
            var minutes = 0;
            for (var i = 0; i < n - 3; i++) {
                if (!isDigit(chars[i])) {
                    return null;
                }
                minutes = minutes * 10 + (chars[i].toNumber() - '0'.toNumber());
            }
            var s1 = chars[n - 2];
            var s2 = chars[n - 1];
            if (!(s1 >= '0' && s1 <= '5') || !isDigit(s2)) {
                return null;
            }
            var seconds = (s1.toNumber() - '0'.toNumber()) * 10 + (s2.toNumber() - '0'.toNumber());
            return minutes * 60 + seconds;
        }

        // Checks the property for one ms value; logs and returns false on failure.
        function checkOne(logger as Test.Logger, ms as Number, seed as Number, step as Number) as Boolean {
            var s = Format.mmss(ms);
            var parsed = parseMmss(s);
            if (parsed == null || parsed != ms / 1000) {
                logger.error("Property 18 failed: seed=" + seed + " step=" + step + " ms=" + ms + " mmss=\"" + s + "\"");
                return false;
            }
            var p = Format.plusMmss(ms);
            if (!p.equals("+" + s)) {
                logger.error("Property 18 failed (plusMmss): seed=" + seed + " step=" + step + " ms=" + ms + " got=\"" + p + "\"");
                return false;
            }
            return true;
        }

        function runSeeds(logger as Test.Logger, firstSeed as Number, lastSeed as Number) as Boolean {
            for (var seed = firstSeed; seed <= lastSeed; seed++) {
                var rng = new Prng(seed);
                for (var step = 0; step < STEPS_PER_SEED; step++) {
                    if (!checkOne(logger, genMs(rng), seed, step)) {
                        return false;
                    }
                }
            }
            return true;
        }
    }

    // Seeds 1..2 (120 iterations) plus fixed boundary values and the null case.
    (:test)
    function formatTimePropertyTestA(logger as Test.Logger) as Boolean {
        var edges = [0, 1, 999, 1000, 59999, 60000, 599999, 600000, 5999999, 6000000, 6303000, 2147483647];
        for (var i = 0; i < edges.size(); i++) {
            if (!FormatProp.checkOne(logger, edges[i] as Number, -1, i)) {
                return false;
            }
        }
        if (!Format.mmss(null).equals("--")) {
            logger.error("Property 18 failed: mmss(null) != \"--\"");
            return false;
        }
        return FormatProp.runSeeds(logger, 1, 2);
    }

    // Seeds 3..4 (120 iterations).
    (:test)
    function formatTimePropertyTestB(logger as Test.Logger) as Boolean {
        return FormatProp.runSeeds(logger, 3, 4);
    }
    // Feature: futbol-activity-tracker, Property 26: Count-down clock display
    // For any Half Length and any increasing sequence of Match Clock values:
    // count up shows clockMs; count down below Half Length shows the remaining
    // time rounded up to the second (mmss "45:00" at kickoff), never
    // increasing as the clock grows; at or after Half Length it equals the
    // count-up value. **Validates: Requirements 3.11**
    (:test)
    function formatCountdownProperty(logger as Test.Logger) as Boolean {
        for (var seed = 2600; seed < 2640; seed++) {
            var rng = new Prng(seed);
            var halfMs = rng.intIn(1, 60) * 60000;
            if (!Format.mmss(Format.displayClockMs(0, halfMs, true)).equals(Format.mmss(halfMs))) {
                logger.error("seed " + seed + ": kickoff shows " + Format.mmss(Format.displayClockMs(0, halfMs, true)));
                return false;
            }
            var prev = halfMs + 1000;
            var clock = 0;
            while (clock < halfMs + 600000) {
                var up = Format.displayClockMs(clock, halfMs, false);
                var down = Format.displayClockMs(clock, halfMs, true);
                var counting = Format.isCountingDown(clock, halfMs, true);
                var msg = null;
                if (up != clock) {
                    msg = "count up " + up;
                } else if (clock < halfMs) {
                    var left = halfMs - clock;
                    var want = ((left + 999) / 1000) * 1000;
                    if (down != want || !counting) {
                        msg = "count down " + down + " want " + want;
                    } else if (down > prev) {
                        msg = "count down increased " + prev + " -> " + down;
                    } else if (down < left || down - left >= 1000) {
                        msg = "not ceil to the second: " + down + " for " + left;
                    }
                    prev = down;
                } else if (down != up || counting) {
                    msg = "after half " + down + " != count up " + up;
                }
                if (msg != null) {
                    logger.error("Property 26 failed: seed " + seed + ", half " + halfMs + ", clock " + clock + ": " + msg);
                    return false;
                }
                clock += rng.intIn(1, 90000);
            }
            // Exactly at Half Length: count-up value.
            if (Format.displayClockMs(halfMs, halfMs, true) != halfMs
                    || Format.displayClockMs(halfMs - 1, halfMs, true) != 1000) {
                logger.error("Property 26 failed: seed " + seed + " boundary");
                return false;
            }
        }
        return true;
    }
}
