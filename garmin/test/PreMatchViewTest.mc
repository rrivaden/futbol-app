import Toybox.Lang;
import Toybox.Position;
import Toybox.Test;

(:test)
module PreMatchViewTests {
    // GPS status mapping (design PreMatchView: `--`/weak/OK from gpsQuality;
    // Error Handling: no fix is accuracy < QUALITY_POOR). Req 1.1.
    // 0 = `--`, 1 = weak, 2 = OK (PreMatchView.GPS_NONE / GPS_WEAK / GPS_OK).
    (:test)
    function gpsStatusMapsQualityLevels(logger as Test.Logger) as Boolean {
        return PreMatchView.gpsStatus(null) == 0
            && PreMatchView.gpsStatus(Position.QUALITY_NOT_AVAILABLE) == 0
            && PreMatchView.gpsStatus(Position.QUALITY_LAST_KNOWN) == 0
            && PreMatchView.gpsStatus(Position.QUALITY_POOR) == 1
            && PreMatchView.gpsStatus(Position.QUALITY_USABLE) == 2
            && PreMatchView.gpsStatus(Position.QUALITY_GOOD) == 2;
    }
}
