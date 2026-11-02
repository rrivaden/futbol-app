import Toybox.Lang;
import Toybox.Position;

// GpsPort adapter (design: "GpsControl (platform)", Req 10.6).
// enableLocationEvents, LOCATION_CONTINUOUS and LOCATION_DISABLE are API 1.0.0.
// The Session records positions itself; the listener only keeps the GPS running.
// Both calls are idempotent: _enabled stops repeated registration.
class GpsControl extends GpsPort {
    private var _enabled as Boolean = false;

    function initialize() {
        GpsPort.initialize();
    }

    function enable() as Void {
        if (_enabled) {
            return;
        }
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        _enabled = true;
    }

    function disable() as Void {
        if (!_enabled) {
            return;
        }
        Position.enableLocationEvents(Position.LOCATION_DISABLE, null);
        _enabled = false;
    }

    // No-op listener.
    function onPosition(info as Position.Info) as Void {
    }
}
