import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module HrZonesTests {
    // Example sanity tests for source/core/HrZones.mc (task 3.6). The full
    // property test (Property 21) is task 3.7.

    (:test)
    function hrZonesExamples(logger as Test.Logger) as Boolean {
        var zones = [100, 120, 140, 160, 180, 200] as Array<Number>;
        var hrs = [99, 100, 110, 120, 121, 140, 159, 160, 180, 181, 200, 230] as Array<Number>;
        var expected = [null, 1, 1, 1, 2, 2, 3, 3, 4, 5, 5, 5] as Array<Number?>;
        for (var i = 0; i < hrs.size(); i++) {
            var got = HrZones.zoneFor(hrs[i], zones);
            if (got != expected[i]) {
                logger.error("hr " + hrs[i] + ": got " + got + ", expected " + expected[i]);
                return false;
            }
        }
        return true;
    }

    (:test)
    function hrZonesNullAndInvalid(logger as Test.Logger) as Boolean {
        var zones = [100, 120, 140, 160, 180, 200] as Array<Number>;
        if (HrZones.zoneFor(null, zones) != null) {
            logger.error("null hr should give null");
            return false;
        }
        if (HrZones.zoneFor(150, null) != null) {
            logger.error("null zones should give null");
            return false;
        }
        if (HrZones.zoneFor(150, [100, 120, 140, 160, 180] as Array<Number>) != null) {
            logger.error("5 values should give null");
            return false;
        }
        if (HrZones.zoneFor(150, [100, 120, 140, 160, 180, 200, 220] as Array<Number>) != null) {
            logger.error("7 values should give null");
            return false;
        }
        if (HrZones.zoneFor(150, [100, 140, 120, 160, 180, 200] as Array<Number>) != null) {
            logger.error("descending pair should give null");
            return false;
        }
        // Equal neighbours are accepted; a boundary hr takes the lowest zone.
        if (HrZones.zoneFor(120, [100, 120, 120, 160, 180, 200] as Array<Number>) != 1) {
            logger.error("equal boundary should give zone 1");
            return false;
        }
        return true;
    }
}
