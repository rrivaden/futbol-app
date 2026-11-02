// Feature: futbol-activity-tracker, Property 19: Unit conversion
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module UnitsPropertyTests {
    // Property 19: for any m >= 0 and mps >= 0, metric conversion gives m/1000 km
    // and mps*3.6 km/h, statute conversion gives m/1609.344 mi and mps*2.2369363
    // mph, within 1e-4 relative error. A null input gives null.
    // **Validates: Requirements 3.9**
    //
    // Expected values are computed in Double from the literal factors in the
    // property statement, independently of the constants in Units.mc. Results are
    // 32-bit Floats (~6e-8 relative precision), so 1e-4 relative is ample; a tiny
    // absolute floor covers expected == 0.
    (:test)
    module UnitsProperty {
        const SEEDS = 100;
        const STEPS = 5;
        const REL_TOL = 1e-4d;
        const ABS_TOL = 1e-9d;
        function close(got as Float?, expected as Double) as Boolean {
            if (got == null) {
                return false;
            }
            var d = got.toDouble() - expected;
            if (d < 0) {
                d = -d;
            }
            var e = expected < 0 ? -expected : expected;
            return d <= REL_TOL * e + ABS_TOL;
        }
        // Distance in metres in [0, 200 km] with centimetre resolution; step 0 is 0.
        function genMetres(rng as Prng, step as Number) as Float {
            if (step == 0) {
                return 0.0;
            }
            return rng.intIn(0, 20000000).toFloat() / 100.0;
        }
        // Speed in m/s in [0, 15] with 1e-5 resolution; step 0 is 0.
        function genMps(rng as Prng, step as Number) as Float {
            if (step == 0) {
                return 0.0;
            }
            return rng.intIn(0, 1500000).toFloat() / 100000.0;
        }
    }
    (:test)
    function unitsPropertyDistance(logger as Test.Logger) as Boolean {
        for (var seed = 1; seed <= UnitsProperty.SEEDS; seed++) {
            var rng = new Prng(seed);
            for (var step = 0; step < UnitsProperty.STEPS; step++) {
                var m = UnitsProperty.genMetres(rng, step);
                var km = Units.distance(m, System.UNIT_METRIC);
                var mi = Units.distance(m, System.UNIT_STATUTE);
                var expKm = m.toDouble() / 1000.0d;
                var expMi = m.toDouble() / 1609.344d;
                if (!UnitsProperty.close(km, expKm) || !UnitsProperty.close(mi, expMi)) {
                    logger.error("seed " + seed + " step " + step + ": m=" + m
                        + " km=" + km + " (exp " + expKm + ") mi=" + mi + " (exp " + expMi + ")");
                    return false;
                }
            }
        }
        return true;
    }
    (:test)
    function unitsPropertySpeed(logger as Test.Logger) as Boolean {
        for (var seed = 1; seed <= UnitsProperty.SEEDS; seed++) {
            var rng = new Prng(seed);
            for (var step = 0; step < UnitsProperty.STEPS; step++) {
                var mps = UnitsProperty.genMps(rng, step);
                var kmh = Units.speed(mps, System.UNIT_METRIC);
                var mph = Units.speed(mps, System.UNIT_STATUTE);
                var expKmh = mps.toDouble() * 3.6d;
                var expMph = mps.toDouble() * 2.2369363d;
                if (!UnitsProperty.close(kmh, expKmh) || !UnitsProperty.close(mph, expMph)) {
                    logger.error("seed " + seed + " step " + step + ": mps=" + mps
                        + " kmh=" + kmh + " (exp " + expKmh + ") mph=" + mph + " (exp " + expMph + ")");
                    return false;
                }
            }
        }
        return true;
    }
    (:test)
    function unitsPropertyNull(logger as Test.Logger) as Boolean {
        var systems = [System.UNIT_METRIC, System.UNIT_STATUTE] as Array<Number>;
        for (var seed = 1; seed <= UnitsProperty.SEEDS; seed++) {
            var rng = new Prng(seed);
            var units = rng.pick(systems as Array) as Number;
            if (Units.distance(null, units) != null || Units.speed(null, units) != null) {
                logger.error("seed " + seed + " step 0: null input with units=" + units + " did not give null");
                return false;
            }
        }
        return true;
    }
}
