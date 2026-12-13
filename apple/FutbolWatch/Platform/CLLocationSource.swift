import CoreLocation
import Foundation

/// Core Location side of `LocationGate` (design `LocationGate` row): `activityType .fitness`,
/// best accuracy, updates from launch so PreMatch shows the GPS status, background updates
/// during a Match. Delegate callbacks copy each `CLLocation` into a `LocationFix` and post to
/// the main actor before any Core call (design "Threading and the tick").
@MainActor
final class CLLocationSource: NSObject, LocationControl, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let log: WatchLog
    weak var gate: LocationGate?
    /// Read-back test diagnostics: Core Location errors so far and the last one.
    private(set) var errors = 0
    private(set) var lastError = "none"

    init(log: WatchLog) {
        self.log = log
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    /// Asks for When In Use access once and starts updates.
    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }

    func matchUpdates(_ on: Bool) {
        // allowsBackgroundLocationUpdates raises an exception when the app declares no
        // location background mode; the Info.plist decides (phase 8 progress, design question 2).
        if Self.declaresLocationBackgroundMode {
            manager.allowsBackgroundLocationUpdates = on
        }
        if on {
            // Restart, so an earlier kCLErrorLocationUnknown cannot leave updates stalled
            // (phase 8 Mac cycle 4: no fix arrived during the Match).
            manager.stopUpdatingLocation()
            manager.startUpdatingLocation()
        }
    }

    /// Read-back test diagnostics: authorization, accuracy authorization, errors.
    var diagnostics: String {
        let auth: String
        switch manager.authorizationStatus {
        case .notDetermined: auth = "notDetermined"
        case .restricted: auth = "restricted"
        case .denied: auth = "denied"
        case .authorizedAlways: auth = "authorizedAlways"
        case .authorizedWhenInUse: auth = "authorizedWhenInUse"
        @unknown default: auth = "unknown"
        }
        let full = manager.accuracyAuthorization == .fullAccuracy
        return "location auth \(auth), full accuracy \(full), errors \(errors) (last \(lastError))"
    }

    private static var declaresLocationBackgroundMode: Bool {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        return modes.contains("location")
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations.map { l in
            LocationFix(
                epochMs: Int64((l.timestamp.timeIntervalSince1970 * 1000).rounded()),
                lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                horizontalAccuracy: l.horizontalAccuracy, speed: l.speed, speedAccuracy: l.speedAccuracy
            )
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for f in fixes { self.gate?.accept(f) }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let msg = String(describing: error)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.errors += 1
                self.lastError = msg
                self.log.d("CLLocationSource", "location error: \(msg)")
            }
        }
    }
}
