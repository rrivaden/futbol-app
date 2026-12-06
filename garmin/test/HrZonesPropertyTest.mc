// Feature: futbol-activity-tracker, Property 21: HR zone lookup
//
// For any ascending 6-element zone array and any hr, zoneFor returns
// z in 1..5 with zones[z-1] <= hr <= zones[z] (5 when above the top). It
// returns null for hr < zones[0], a null hr, or invalid zones.
// Validates: Requirements 3.3
//
// Each iteration builds its own Prng from (base seed + iteration), so a
// failing seed logged here replays exactly with `new Prng(seed)`.
import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module HrZonesPropertyTests {
    (:test)
    module HrZonesProp {
        const ITERATIONS = 200;
        const SEED_VALID = 2100;
        const SEED_INVALID = 2150000;

        // Non-decreasing 6-element zone array. About 1 in 4 steps is zero so
        // equal neighbours are covered.
        function genZones(rng as Prng) as Array<Number> {
            var zones = new [6] as Array<Number>;
            zones[0] = rng.intIn(40, 120);
            for (var i = 1; i < 6; i++) {
                var step = rng.intIn(0, 3) == 0 ? 0 : rng.intIn(1, 30);
                zones[i] = zones[i - 1] + step;
            }
            return zones;
        }

        // hr below, inside, on a boundary, next to a boundary, or above the zones.
        function genHr(rng as Prng, zones as Array<Number>) as Number {
            var kind = rng.intIn(0, 4);
            if (kind == 0) {
                return zones[0] - rng.intIn(1, 50);
            } else if (kind == 1) {
                return rng.intIn(zones[0], zones[5]);
            } else if (kind == 2) {
                return zones[rng.intIn(0, 5)];
            } else if (kind == 3) {
                return zones[rng.intIn(0, 5)] + (rng.bool() ? 1 : -1);
            }
            return zones[5] + rng.intIn(1, 60);
        }

        function describe(zones as Array<Number>?) as String {
            if (zones == null) {
                return "null";
            }
            var s = "[";
            for (var i = 0; i < zones.size(); i++) {
                s += (i > 0 ? "," : "") + zones[i];
            }
            return s + "]";
        }

        function fail(logger as Test.Logger, seed as Number, step as String, msg as String) as Boolean {
            logger.error("Property 21 failed: seed " + seed + ", step " + step + ": " + msg);
            return false;
        }

        // An invalid array: wrong size (0..5 or 7..9) or a strictly decreasing pair.
        function genInvalid(rng as Prng) as Array<Number> {
            var base = genZones(rng);
            if (rng.bool()) {
                var size = rng.bool() ? rng.intIn(0, 5) : rng.intIn(7, 9);
                var out = new [size] as Array<Number>;
                for (var i = 0; i < size; i++) {
                    out[i] = i < 6 ? base[i] : base[5] + rng.intIn(0, 30) * (i - 5);
                }
                return out;
            }
            var k = rng.intIn(0, 4);
            base[k + 1] = base[k] - rng.intIn(1, 30);
            return base;
        }
    }

    // Valid zones: the result satisfies the zone bounds, takes the lowest zone on
    // a boundary, is 5 above the top, and is null below zones[0] or for null hr.
    (:test)
    function hrZonesPropertyValid(logger as Test.Logger) as Boolean {
        for (var it = 0; it < HrZonesProp.ITERATIONS; it++) {
            var seed = HrZonesProp.SEED_VALID + it;
            var rng = new Prng(seed);
            var zones = HrZonesProp.genZones(rng);
            var ctx = "zones " + HrZonesProp.describe(zones);
            if (!HrZones.isValid(zones)) {
                return HrZonesProp.fail(logger, seed, "isValid", ctx + " rejected");
            }
            if (HrZones.zoneFor(null, zones) != null) {
                return HrZonesProp.fail(logger, seed, "null-hr", ctx + " gave non-null");
            }
            for (var j = 0; j < 5; j++) {
                var hr = HrZonesProp.genHr(rng, zones);
                var step = "hr#" + j;
                var c = ctx + " hr " + hr;
                var z = HrZones.zoneFor(hr, zones);
                if (hr < zones[0]) {
                    if (z != null) {
                        return HrZonesProp.fail(logger, seed, step, c + " below zones[0] gave " + z);
                    }
                    continue;
                }
                if (z == null || z < 1 || z > 5) {
                    return HrZonesProp.fail(logger, seed, step, c + " gave " + z);
                }
                var zn = z as Number;
                if (hr > zones[5]) {
                    if (zn != 5) {
                        return HrZonesProp.fail(logger, seed, step, c + " above top gave " + zn);
                    }
                    continue;
                }
                if (!(zones[zn - 1] <= hr && hr <= zones[zn])) {
                    return HrZonesProp.fail(logger, seed, step, c + " outside zone " + zn);
                }
                // Lowest such zone: zone zn-1 must not also contain hr.
                if (zn > 1 && hr <= zones[zn - 1]) {
                    return HrZonesProp.fail(logger, seed, step, c + " zone " + zn + " not lowest");
                }
            }
        }
        return true;
    }

    // Invalid zones (null, wrong size, a decreasing pair): isValid is false and
    // zoneFor is null for every hr.
    (:test)
    function hrZonesPropertyInvalid(logger as Test.Logger) as Boolean {
        for (var it = 0; it < HrZonesProp.ITERATIONS; it++) {
            var seed = HrZonesProp.SEED_INVALID + it;
            var rng = new Prng(seed);
            var zones = (it % 20 == 0) ? null : HrZonesProp.genInvalid(rng);
            var ctx = "zones " + HrZonesProp.describe(zones);
            if (HrZones.isValid(zones)) {
                return HrZonesProp.fail(logger, seed, "isValid", ctx + " accepted");
            }
            for (var j = 0; j < 5; j++) {
                var hr = rng.intIn(0, 250);
                var z = HrZones.zoneFor(hr, zones);
                if (z != null) {
                    return HrZonesProp.fail(logger, seed, "hr#" + j, ctx + " hr " + hr + " gave " + z);
                }
            }
        }
        return true;
    }
}
