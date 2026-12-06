import Toybox.Lang;
import Toybox.System;

// Unit conversion for distance and speed (design: "Format, Units, HrZones, Layout").
// `units` is the device unit system, System.getDeviceSettings().distanceUnits /
// paceUnits (System.UNIT_METRIC or System.UNIT_STATUTE). Only the UNIT_* constants
// are used here; core code never reads device settings itself (Req 3.9).
// Any value other than UNIT_STATUTE is treated as metric.
module Units {

    const METRES_PER_KM = 1000.0;
    const METRES_PER_MILE = 1609.344;
    const KMH_PER_MPS = 3.6;
    const MPH_PER_MPS = 2.2369363;

    // Metres -> km (UNIT_METRIC) or mi (UNIT_STATUTE). Null in, null out.
    function distance(m as Float?, units as Number) as Float? {
        if (m == null) {
            return null;
        }
        if (units == System.UNIT_STATUTE) {
            return m / METRES_PER_MILE;
        }
        return m / METRES_PER_KM;
    }

    // m/s -> km/h (UNIT_METRIC) or mph (UNIT_STATUTE). Null in, null out.
    function speed(mps as Float?, units as Number) as Float? {
        if (mps == null) {
            return null;
        }
        if (units == System.UNIT_STATUTE) {
            return mps * MPH_PER_MPS;
        }
        return mps * KMH_PER_MPS;
    }
}
