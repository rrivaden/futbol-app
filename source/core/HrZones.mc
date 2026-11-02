import Toybox.Lang;

// Core HR-zone lookup (design: "Format, Units, HrZones, Layout (core)").
// Pure function, no WatchUi or device-only modules. The zone array comes from
// UserProfile.getHeartRateZones(HR_ZONE_SPORT_GENERIC) in the UI layer:
// [zone1 min, zone1 max, zone2 max, zone3 max, zone4 max, zone5 max].
module HrZones {

    const ZONE_COUNT = 5;

    // Returns the zone 1..5 such that zones[z-1] <= hr <= zones[z], picking the
    // lowest such z when hr sits on a boundary (upper bounds are inclusive).
    // HR above zones[5] returns 5.
    // Returns null when hr is null, zones is null, zones is not 6 values in
    // ascending (non-decreasing) order, or hr < zones[0].
    function zoneFor(hr as Number?, zones as Array<Number>?) as Number? {
        if (hr == null || !isValid(zones)) {
            return null;
        }
        var z = zones as Array<Number>;
        if (hr < z[0]) {
            return null;
        }
        for (var i = 1; i <= ZONE_COUNT; i++) {
            if (hr <= z[i]) {
                return i;
            }
        }
        return ZONE_COUNT;
    }

    // True for exactly ZONE_COUNT + 1 values with zones[i] <= zones[i+1].
    function isValid(zones as Array<Number>?) as Boolean {
        if (zones == null || zones.size() != ZONE_COUNT + 1) {
            return false;
        }
        for (var i = 0; i < ZONE_COUNT; i++) {
            if (zones[i] > zones[i + 1]) {
                return false;
            }
        }
        return true;
    }
}
