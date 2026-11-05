import Toybox.Lang;

// Per-Period stats (design: Data Models, "PeriodStats"). Produced only by
// PeriodStatsAccumulator. Missing data is null, never zero (Req 5.5, 5.6).
class PeriodStats {
    var period as Number;                // 1..4, never null
    var durationMs as Number = 0;        // Match Clock at end, includes stoppage
    var stoppageMs as Number = 0;        // 0 if none
    var playingMs as Number = 0;         // time On pitch in this Period, <= durationMs
    var sidelineMs as Number = 0;        // time on the Sideline in this Period
    var distanceM as Float? = null;      // null: no distance data, or playingMs == 0
    var avgHr as Number? = null;         // null: no HR sample while the timer ran
    var maxHr as Number? = null;         // null: no HR sample while the timer ran
    var maxSpeedMps as Float? = null;    // null: no speed sample while the timer ran

    function initialize(period as Number) {
        self.period = period;
    }
}
