import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module UnitsTests {
    // Minimal sanity checks for Units (task 3.4). The full property test is Property 19 (task 3.5).

    (:test)
    module UnitsTestUtil {
        function near(a as Float?, b as Float) as Boolean {
            if (a == null) {
                return false;
            }
            var d = a - b;
            if (d < 0) {
                d = -d;
            }
            return d <= 1e-4 * (b < 0 ? -b : b) + 1e-6;
        }
    }
    (:test)
    function unitsSanityTest(logger as Test.Logger) as Boolean {
        var ok = true;
        ok = ok && UnitsTestUtil.near(Units.distance(1500.0, System.UNIT_METRIC), 1.5);
        ok = ok && UnitsTestUtil.near(Units.distance(1609.344, System.UNIT_STATUTE), 1.0);
        ok = ok && UnitsTestUtil.near(Units.speed(10.0, System.UNIT_METRIC), 36.0);
        ok = ok && UnitsTestUtil.near(Units.speed(1.0, System.UNIT_STATUTE), 2.2369363);
        ok = ok && UnitsTestUtil.near(Units.distance(0.0, System.UNIT_METRIC), 0.0);
        ok = ok && Units.distance(null, System.UNIT_METRIC) == null;
        ok = ok && Units.distance(null, System.UNIT_STATUTE) == null;
        ok = ok && Units.speed(null, System.UNIT_METRIC) == null;
        ok = ok && Units.speed(null, System.UNIT_STATUTE) == null;
        if (!ok) {
            logger.error("Units sanity check failed");
        }
        return ok;
    }
}
