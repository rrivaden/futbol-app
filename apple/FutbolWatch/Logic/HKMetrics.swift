import Foundation
import FutbolCore

/// `MetricsPort` of the Watch_App (design `HKMetrics` row): a cache fed on the main actor with
/// plain values that `Platform/HKBuilderDelegateShim` copies from the
/// `HKLiveWorkoutBuilderDelegate` callbacks, and `LocationGate` from Core Location.
///
/// - `elapsedTimeMs = nowMs − startedAtMs` (design "Ports"), pauses included; nil before
///   kickoff. `startedAtMs` is handed over by `HKRecorder` at the first `start()` (or from the
///   kickoff journal entry after recovery).
/// - `timerTimeMs` is the builder's `elapsedTime` (paused time excluded), diagnostic only.
/// - Calories = active + basal energy sums = total kcal (S6, Parity F9); distance is the larger
///   of the builder's `distanceWalkingRunning` sum and the route sum from `LocationGate` (the
///   design's S6 fallback "distance from route", phase 8 decision 15: the simulator's builder
///   distance stays near 0 while the route moves).
/// - Speed and max speed from accepted fixes (`CLLocation.speed` with `speedAccuracy` ≥ 0).
/// - `hrSensorOk`: an HR sample within the last 10 s (nil before any sample).
/// - Validation rules "Sensor values": HR 20..250, speed 0..15 m/s, distance ≥ 0 and not
///   decreasing, calories ≥ 0; a bad value becomes nil (a decreasing distance keeps the
///   previous value), logged at D.
@MainActor
final class HKMetrics: @preconcurrency MetricsPort {
    static let tag = "HKMetrics"
    static let hrFreshMs: Int64 = 10_000

    private let time: TimeSource
    private let log: Logger
    /// `nowMs` of the first successful `start()` of the Match; nil outside a Match.
    private(set) var startedAtMs: Int64?
    /// HR samples during a Match go to the sample log.
    var hrSink: ((HrSample) -> Void)?

    private var hr: Int?
    private var hrAtMs: Int64?
    private var avgHr: Int?
    private var maxHr: Int?
    private var activeKcal: Double?
    private var basalKcal: Double?
    private var distanceM: Double?
    /// Sum of the distances between consecutive accepted fixes of this Match (`LocationGate`).
    private(set) var routeDistanceM: Double?
    /// The builder's `distanceWalkingRunning` sum as last delivered (diagnostics).
    var builderDistanceM: Double? { distanceM }
    private var timerMs: Int64?
    private var speedMps: Double?
    private var maxSpeedMps: Double?
    private var gps: GpsQuality = .none

    init(time: TimeSource, log: Logger) {
        self.time = time
        self.log = log
    }

    /// Kickoff (or recovery): Match values restart, `elapsedTimeMs` counts from `startedAtMs`.
    func matchStarted(at startedAtMs: Int64) {
        self.startedAtMs = startedAtMs
        avgHr = nil
        maxHr = nil
        activeKcal = nil
        basalKcal = nil
        distanceM = nil
        routeDistanceM = nil
        timerMs = nil
        maxSpeedMps = nil
    }

    /// Save or Discard done: back to the PreMatch values (the live HR and GPS stay).
    func matchEnded() {
        matchStarted(at: 0)
        startedAtMs = nil
    }

    func heartRate(_ bpm: Double, epochMs: Int64) {
        guard bpm.isFinite, bpm >= 20, bpm <= 250 else {
            log.d(Self.tag, "HR \(bpm) dropped")
            hr = nil
            return
        }
        let v = Int(bpm.rounded())
        hr = v
        hrAtMs = time.nowMs()
        if startedAtMs != nil { hrSink?(HrSample(epochMs: epochMs, bpm: v)) }
    }

    func heartRateStats(average: Double?, maximum: Double?) {
        avgHr = Self.hrValue(average)
        maxHr = Self.hrValue(maximum)
    }

    /// Active energy sum of the workout so far (kcal).
    func activeEnergy(_ kcal: Double) { activeKcal = Self.nonNegative(kcal) }

    /// Basal energy sum of the workout so far (kcal).
    func basalEnergy(_ kcal: Double) { basalKcal = Self.nonNegative(kcal) }

    func distance(_ m: Double) {
        guard m.isFinite, m >= 0 else {
            log.d(Self.tag, "distance \(m) dropped")
            return
        }
        if let d = distanceM, m < d {
            log.d(Self.tag, "decreasing distance kept at \(d)")
            return
        }
        distanceM = m
    }

    /// One step of the route distance (m) between two consecutive accepted fixes.
    func routeDistance(add m: Double) {
        guard startedAtMs != nil, m.isFinite, m >= 0 else { return }
        routeDistanceM = (routeDistanceM ?? 0) + m
    }
    /// The shown distance: the larger of the builder sum and the route sum; nil when neither.
    var shownDistanceM: Double? {
        switch (distanceM, routeDistanceM) {
        case let (b?, r?): return max(b, r)
        case let (b?, nil): return b
        case let (nil, r?): return r
        case (nil, nil): return nil
        }
    }
    /// `HKLiveWorkoutBuilder.elapsedTime` in seconds.
    func builderElapsed(_ seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        timerMs = Int64((seconds * 1000).rounded())
    }

    /// Speed of an accepted fix; nil when the fix has no valid speed.
    func speed(_ mps: Double?) {
        guard let mps, mps.isFinite, mps >= 0, mps <= 15 else {
            speedMps = nil
            return
        }
        speedMps = mps
        if startedAtMs != nil, mps > (maxSpeedMps ?? -1) { maxSpeedMps = mps }
    }

    func gpsQuality(_ q: GpsQuality) { gps = q }

    func read() -> MetricsSnapshot {
        let now = time.nowMs()
        let kcal: Int?
        if activeKcal == nil && basalKcal == nil {
            kcal = nil
        } else {
            kcal = Int(((activeKcal ?? 0) + (basalKcal ?? 0)).rounded())
        }
        return MetricsSnapshot(
            timerTimeMs: startedAtMs != nil ? timerMs : nil,
            elapsedTimeMs: startedAtMs.map { now - $0 },
            distanceM: startedAtMs != nil ? shownDistanceM : nil,
            hr: hr,
            avgHr: avgHr,
            maxHr: maxHr,
            speedMps: speedMps,
            maxSpeedMps: maxSpeedMps,
            calories: startedAtMs != nil ? kcal : nil,
            gps: gps,
            hrSensorOk: hrAtMs.map { now - $0 <= Self.hrFreshMs }
        )
    }

    private static func hrValue(_ v: Double?) -> Int? {
        guard let v, v.isFinite, v >= 20, v <= 250 else { return nil }
        return Int(v.rounded())
    }

    private static func nonNegative(_ v: Double?) -> Double? {
        guard let v, v.isFinite, v >= 0 else { return nil }
        return v
    }
}
