import CoreLocation
import Foundation
import FutbolCore
import HealthKit

/// `WorkoutBackend` on HealthKit (design `HKRecorder` row, S6): an `HKWorkoutSession` with its
/// `HKLiveWorkoutBuilder` (`.soccer`, `.outdoor`), an `HKWorkoutRouteBuilder`, and a non-live
/// `HKWorkoutBuilder` for Matches saved after recovery. HealthKit callbacks run on its queues;
/// every result is posted to the main actor. Completion-handler APIs are wrapped in
/// continuations so no HealthKit object crosses an actor boundary.
@MainActor
final class HKWorkoutBackend: NSObject, WorkoutBackend, HKWorkoutSessionDelegate {
    nonisolated static let tag = "HKWorkoutBackend"

    private let store: HKHealthStore
    private let builderDelegate: HKBuilderDelegateShim
    private let log: WatchLog

    var onEvent: ((BackendEvent) -> Void)?

    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var routePoints = 0
    /// Read-back test diagnostics: the last route outcome and failed inserts.
    private(set) var routeDiagnostics = "no route finished"
    private var routeInsertFailures = 0
    private var workout: HKWorkout?
    private var failed = false

    // Recovery state.
    private var recoverDone: (@MainActor (Bool) -> Void)?
    private var recoverInFlight = false
    /// After `discardLateSession`, or once recovery has answered, a recovered session that no
    /// Match owns is ended and discarded.
    private var recoveryClosed = false
    private var owned = false

    init(store: HKHealthStore, builderDelegate: HKBuilderDelegateShim, log: WatchLog) {
        self.store = store
        self.builderDelegate = builderDelegate
        self.log = log
    }

    static func configuration() -> HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .soccer
        c.locationType = .outdoor
        return c
    }

    private static func date(_ epochMs: Int64) -> Date { Date(timeIntervalSince1970: Double(epochMs) / 1000) }

    // MARK: - Live session

    func createSession() -> Bool {
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: Self.configuration())
            attach(s)
            owned = true
            s.prepare()
            return true
        } catch {
            log.e(Self.tag, "HKWorkoutSession failed: \(error)")
            return false
        }
    }

    /// Wires a new or recovered session. S6: the recovered builder had no `dataSource`, so a
    /// new `HKLiveWorkoutDataSource` is assigned before collecting.
    private func attach(_ s: HKWorkoutSession) {
        session = s
        s.delegate = self
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: Self.configuration())
        b.delegate = builderDelegate
        builder = b
        routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        routePoints = 0
        routeInsertFailures = 0
        workout = nil
        failed = false
    }

    func begin(atEpochMs: Int64) {
        guard let s = session, let b = builder else { return }
        let d = Self.date(atEpochMs)
        s.startActivity(with: d)
        b.beginCollection(withStart: d) { ok, error in
            if ok { return }
            let msg = String(describing: error)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.failed = true
                    self.onEvent?(.failed("beginCollection: \(msg)"))
                }
            }
        }
    }

    func pause() { session?.pause() }

    func resume() { session?.resume() }

    func addLap(atEpochMs: Int64) {
        guard let b = builder else { return }
        let e = HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: Self.date(atEpochMs), duration: 0), metadata: nil)
        let log = self.log
        b.addWorkoutEvents([e]) { ok, error in
            if !ok { log.w(Self.tag, "lap event failed: \(String(describing: error))") }
        }
    }

    func addRoute(_ p: RoutePoint) {
        guard let rb = routeBuilder else { return }
        routePoints += 1
        let log = self.log
        rb.insertRouteData([Self.location(p)]) { ok, error in
            if !ok { log.d(Self.tag, "route point failed: \(String(describing: error))") }
            if !ok {
                DispatchQueue.main.async { MainActor.assumeIsolated { self.routeInsertFailures += 1 } }
            }
        }
    }

    private static func location(_ p: RoutePoint) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), altitude: 0,
            horizontalAccuracy: p.accuracyM ?? 0, verticalAccuracy: -1, course: -1,
            speed: p.speedMps ?? -1, timestamp: date(p.epochMs)
        )
    }

    private static func metadata(_ m: [String: HealthValue]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in m {
            switch v {
            case .int(let n): out[k] = NSNumber(value: n)
            case .text(let s): out[k] = s as NSString
            }
        }
        return out
    }

    private static func events(_ segments: [HealthSegment], laps: [Int64] = []) -> [HKWorkoutEvent] {
        segments.map { s in
            HKWorkoutEvent(
                type: .segment,
                dateInterval: DateInterval(start: date(s.startEpochMs), end: date(max(s.startEpochMs, s.endEpochMs))),
                metadata: metadata(s.metadata)
            )
        } + laps.map { HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: date($0), duration: 0), metadata: nil) }
    }

    func addSegments(_ s: [HealthSegment]) async -> Bool {
        guard let b = builder else { return false }
        let events = Self.events(s)
        return await withCheckedContinuation { c in
            b.addWorkoutEvents(events) { ok, _ in c.resume(returning: ok) }
        }
    }

    func addMetadata(_ m: [String: HealthValue]) async -> Bool {
        guard let b = builder else { return false }
        let md = Self.metadata(m)
        return await withCheckedContinuation { c in
            b.addMetadata(md) { ok, _ in c.resume(returning: ok) }
        }
    }

    func end() { session?.end() }

    func endCollection(atEpochMs: Int64) async -> Bool {
        guard let b = builder else { return false }
        let d = Self.date(atEpochMs)
        return await withCheckedContinuation { c in
            b.endCollection(withEnd: d) { ok, _ in c.resume(returning: ok) }
        }
    }

    func finishWorkout() async -> Bool {
        guard let b = builder else { return false }
        let w: HKWorkout? = await withCheckedContinuation { c in
            b.finishWorkout { w, error in
                if w == nil { NSLog("finishWorkout: %@", String(describing: error)) }
                c.resume(returning: w)
            }
        }
        workout = w
        return w != nil
    }

    func finishRoute() async -> Bool {
        guard let w = workout else {
            routeDiagnostics = "finishRoute: no workout"
            return false
        }
        guard let rb = routeBuilder, routePoints > 0 else {
            routeDiagnostics = "finishRoute skipped: builder \(routeBuilder != nil), points \(routePoints)"
            return true // no route, nothing to finish
        }
        let points = routePoints, failures = routeInsertFailures
        let result: String = await withCheckedContinuation { c in
            rb.finishRoute(with: w, metadata: nil) { route, error in
                c.resume(returning: route != nil ? "ok" : "failed \(String(describing: error))")
            }
        }
        routeDiagnostics = "finishRoute \(result): points \(points), insert failures \(failures)"
        return result == "ok"
    }

    var builderUsable: Bool { builder != nil && !failed }

    func discard() {
        session?.end()
        builder?.discardWorkout()
        routeBuilder?.discard()
    }

    func close() {
        session = nil
        builder = nil
        routeBuilder = nil
        routePoints = 0
        routeInsertFailures = 0
        workout = nil
        failed = false
        owned = false
    }

    // MARK: - Recovery

    /// `AppDelegate.handleActiveWorkoutRecovery()`: the system relaunched us for a session.
    func systemRequestedRecovery() {
        startRecoveryCall()
    }

    func recoverActiveSession(_ done: @escaping @MainActor (Bool) -> Void) {
        if session != nil && !owned {
            owned = true
            done(true)
            return
        }
        recoverDone = done
        startRecoveryCall()
    }

    private func startRecoveryCall() {
        if recoverInFlight || session != nil { return }
        recoverInFlight = true
        store.recoverActiveWorkoutSession { s, error in
            let msg = error.map { String(describing: $0) }
            let session = s
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.recoverInFlight = false
                    if let msg { self.log.i(Self.tag, "no session recovered: \(msg)") }
                    self.recovered(session)
                }
            }
        }
    }

    private func recovered(_ s: HKWorkoutSession?) {
        guard let s else {
            if let d = recoverDone {
                recoverDone = nil
                recoveryClosed = true
                d(false)
            }
            return
        }
        if recoveryClosed && recoverDone == nil {
            log.w(Self.tag, "late recovered session ended and discarded")
            s.end()
            s.associatedWorkoutBuilder().discardWorkout()
            return
        }
        attach(s)
        if let d = recoverDone {
            recoverDone = nil
            recoveryClosed = true
            owned = true
            d(true)
        }
    }

    func discardLateSession() {
        recoveryClosed = true
        recoverDone = nil
        if session != nil {
            log.w(Self.tag, "recovered session no Match owns ended and discarded")
            discard()
            close()
        }
    }

    func workoutExists(matchId: String) async -> Bool? {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HealthMapping.matchId, allowedValues: [matchId])
        let store = self.store
        return await withCheckedContinuation { c in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate, limit: 1, sortDescriptors: nil) { _, samples, error in
                c.resume(returning: error != nil ? nil : !(samples ?? []).isEmpty)
            }
            store.execute(q)
        }
    }

    func saveRecovered(_ r: MatchRecord, segments: [HealthSegment], laps: [Int64], metadata: [String: HealthValue]) async -> Bool {
        let b = HKWorkoutBuilder(healthStore: store, configuration: Self.configuration(), device: .local())
        let start = Self.date(r.startEpochMs)
        let end = Self.date(max(r.startEpochMs, r.endEpochMs))
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var samples: [HKSample] = r.hr.map { s in
            let d = Self.date(s.epochMs)
            return HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: bpm, doubleValue: Double(s.bpm)), start: d, end: d)
        }
        if let m = r.totals.distanceM, m > 0 {
            samples.append(HKQuantitySample(
                type: HKQuantityType(.distanceWalkingRunning), quantity: HKQuantity(unit: .meter(), doubleValue: m), start: start, end: end
            ))
        }
        let events = Self.events(segments, laps: laps)
        let md = Self.metadata(metadata)
        let began: Bool = await withCheckedContinuation { c in b.beginCollection(withStart: start) { ok, _ in c.resume(returning: ok) } }
        guard began else { return false }
        if !samples.isEmpty {
            let ok: Bool = await withCheckedContinuation { c in b.add(samples) { ok, _ in c.resume(returning: ok) } }
            guard ok else { return false }
        }
        if !events.isEmpty {
            let ok: Bool = await withCheckedContinuation { c in b.addWorkoutEvents(events) { ok, _ in c.resume(returning: ok) } }
            guard ok else { return false }
        }
        let mdOk: Bool = await withCheckedContinuation { c in b.addMetadata(md) { ok, _ in c.resume(returning: ok) } }
        guard mdOk else { return false }
        let ended: Bool = await withCheckedContinuation { c in b.endCollection(withEnd: end) { ok, _ in c.resume(returning: ok) } }
        guard ended else { return false }
        let w: HKWorkout? = await withCheckedContinuation { c in b.finishWorkout { w, _ in c.resume(returning: w) } }
        guard let w else { return false }
        if r.route.isEmpty { return true }
        let rb = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        let locations = r.route.map(Self.location)
        let inserted: Bool = await withCheckedContinuation { c in rb.insertRouteData(locations) { ok, _ in c.resume(returning: ok) } }
        guard inserted else { return true } // the workout is saved; the route is best effort
        let _: Bool = await withCheckedContinuation { c in rb.finishRoute(with: w, metadata: nil) { route, _ in c.resume(returning: route != nil) } }
        return true
    }

    // MARK: - HKWorkoutSessionDelegate

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState, date: Date
    ) {
        guard toState == .ended else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onEvent?(.ended) }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let msg = String(describing: error)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.failed = true
                self.onEvent?(.failed(msg))
            }
        }
    }
}
