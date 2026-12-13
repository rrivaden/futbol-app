import Foundation
import FutbolCore

/// One Core Location fix as plain values (`Platform/CLLocationSource` copies a `CLLocation`).
struct LocationFix: Equatable, Sendable {
    var epochMs: Int64
    var lat: Double
    var lon: Double
    /// `horizontalAccuracy` in m; negative = invalid.
    var horizontalAccuracy: Double
    /// `CLLocation.speed` in m/s; negative = invalid.
    var speed: Double
    /// `speedAccuracy`; negative = the speed is invalid.
    var speedAccuracy: Double
}

/// What `LocationGate` switches on the platform side (`CLLocationSource`): background updates
/// during a Match.
@MainActor
protocol LocationControl: AnyObject {
    func matchUpdates(_ on: Bool)
}

/// `GpsPort` of the Watch_App (design `LocationGate` row). Fixes arrive from
/// `CLLocationSource` on the main actor in every state, so PreMatch shows the GPS status
/// (design Parity F1: accuracy < 0 `--`, > 20 m weak, ≤ 20 m OK). Only while enabled, and only
/// while the recorder owns a live workout (`routeOpen`), an accepted fix (accuracy ≤ 50 m,
/// lat −90..90, lon −180..180) goes to the route builder and the sample log, with `speedMps` =
/// `CLLocation.speed`, nil when `speedAccuracy` < 0 (design "Match_Record" route items). A
/// dropped fix is logged at D.
@MainActor
final class LocationGate: @preconcurrency GpsPort {
    static let tag = "LocationGate"
    static let okAccuracyM = 20.0
    static let maxAccuracyM = 50.0

    private let metrics: HKMetrics?
    private let control: LocationControl?
    private let log: Logger
    private(set) var enabled = false
    /// Fix counters for the Mac read-back test diagnostics: every fix, fixes while enabled,
    /// valid fixes while enabled, and points given to the sinks.
    private(set) var fixesSeen = 0, fixesEnabled = 0, fixesValid = 0, fixesRouted = 0
    /// True while the recorder owns a live workout; false keeps the gate cache-only
    /// (recovery wait, Match recovered without a session).
    var routeOpen: () -> Bool = { true }
    /// Accepted points: the route builder.
    var routeSink: ((RoutePoint) -> Void)?
    /// Accepted points: the sample log.
    var sampleSink: ((RoutePoint) -> Void)?

    init(metrics: HKMetrics?, control: LocationControl?, log: Logger) {
        self.metrics = metrics
        self.control = control
        self.log = log
    }

    func enable() {
        enabled = true
        control?.matchUpdates(true)
    }

    func disable() {
        enabled = false
        control?.matchUpdates(false)
    }

    static func quality(_ accuracy: Double) -> GpsQuality {
        if !accuracy.isFinite || accuracy < 0 { return .none }
        return accuracy > okAccuracyM ? .weak : .ok
    }

    /// The fix's own speed, nil when `speedAccuracy` < 0 or the speed is negative.
    static func speed(_ f: LocationFix) -> Double? {
        if f.speedAccuracy < 0 || f.speed < 0 || !f.speed.isFinite { return nil }
        return f.speed
    }

    static func isValid(_ f: LocationFix) -> Bool {
        f.horizontalAccuracy.isFinite && f.horizontalAccuracy >= 0 && f.horizontalAccuracy <= maxAccuracyM
            && f.lat.isFinite && f.lon.isFinite && (-90...90).contains(f.lat) && (-180...180).contains(f.lon)
    }

    func accept(_ f: LocationFix) {
        MainThread.check()
        fixesSeen += 1
        metrics?.gpsQuality(Self.quality(f.horizontalAccuracy))
        guard enabled else { return }
        fixesEnabled += 1
        guard Self.isValid(f) else {
            log.d(Self.tag, "fix dropped (accuracy \(f.horizontalAccuracy))")
            return
        }
        fixesValid += 1
        let sp = Self.speed(f)
        metrics?.speed(sp)
        guard routeOpen() else { return }
        let p = RoutePoint(epochMs: f.epochMs, lat: f.lat, lon: f.lon, accuracyM: f.horizontalAccuracy, speedMps: sp)
        fixesRouted += 1
        routeSink?(p)
        sampleSink?(p)
    }
}
