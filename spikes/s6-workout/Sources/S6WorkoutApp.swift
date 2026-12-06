// Spike S6 (throwaway): a watch-only app that runs one real `.soccer`
// HKWorkoutSession on the watch simulator and reports what happens as
// stderr lines `S6 RESULT key=value` (plus `S6 PHASE`, `S6 TICK`, `S6 NOTE`).
// Every line is also appended to Documents/s6.log in the app's data
// container, so run-s6.sh can read the output of a process it did not launch
// (the UI tests, or a system relaunch for workout recovery).
// No heart rate values and no coordinates are written, only counts and states.
//
// Launch arguments (UserDefaults):
//   -S6RequestAuth YES        request HealthKit authorization at launch
//   -S6Scenario workout       prepare, 15 s, start, 75 s running, pause,
//                             150 s paused, report, then wait to be killed
//   -S6Scenario recover       recoverActiveWorkoutSession, collect 12 s of
//                             locations, end, finishWorkout, finishRoute, query
//   -S6RunId <id>             metadata value used to query the saved workout
import CoreLocation
import HealthKit
import SwiftUI
import WatchKit

enum Out {
    private static let queue = DispatchQueue(label: "s6.out")
    static let logURL: URL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("s6.log")
    static func line(_ text: String) {
        let data = Data("\(text)\n".utf8)
        queue.sync {
            FileHandle.standardError.write(data)
            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: logURL)
            }
        }
    }
    static func result(_ key: String, _ value: String) { line("S6 RESULT \(key)=\(value)") }
    static func phase(_ name: String) {
        line("S6 PHASE \(name) t=\(Int(Date().timeIntervalSince1970))")
        DispatchQueue.main.async { Spike.shared.phaseLabel = name }
    }
}

func short(_ error: Error) -> String {
    let ns = error as NSError
    return "\(ns.domain):\(ns.code)"
}

func errText(_ error: Error?) -> String { error.map { short($0) } ?? "none" }

func stateName(_ state: HKWorkoutSessionState) -> String {
    switch state {
    case .notStarted: return "notStarted"
    case .running: return "running"
    case .ended: return "ended"
    case .paused: return "paused"
    case .prepared: return "prepared"
    case .stopped: return "stopped"
    @unknown default: return "unknown(\(state.rawValue))"
    }
}

func authName(_ status: HKAuthorizationStatus) -> String {
    switch status {
    case .notDetermined: return "notDetermined"
    case .sharingDenied: return "sharingDenied"
    case .sharingAuthorized: return "sharingAuthorized"
    @unknown default: return "other"
    }
}

func shortId(_ type: HKObjectType) -> String {
    type.identifier
        .replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "")
        .replacingOccurrences(of: "HKDataType", with: "")
}

enum Types {
    static let workout = HKObjectType.workoutType()
    static let route = HKSeriesType.workoutRoute()
    static let heartRate = HKQuantityType(.heartRate)
    static let active = HKQuantityType(.activeEnergyBurned)
    static let basal = HKQuantityType(.basalEnergyBurned)
    static let distance = HKQuantityType(.distanceWalkingRunning)
    static let named: [(String, HKSampleType)] = [
        ("workout", workout as HKSampleType), ("route", route as HKSampleType),
        ("hr", heartRate as HKSampleType), ("active", active as HKSampleType),
        ("basal", basal as HKSampleType), ("distance", distance as HKSampleType),
    ]
    static var share: Set<HKSampleType> { Set(named.map { $0.1 }) }
    static var read: Set<HKObjectType> { Set(named.map { $0.1 as HKObjectType }) }
}

struct TickStats {
    var ticks = 0
    var maxGap = 0.0
    var haptics = 0
}

final class Spike: NSObject, ObservableObject, HKWorkoutSessionDelegate,
    HKLiveWorkoutBuilderDelegate, CLLocationManagerDelegate, @unchecked Sendable
{
    static let shared = Spike()
    let store = HKHealthStore()
    @Published var authStatus = "unknown"
    @Published var phaseLabel = "idle"
    @Published var tickCount = 0
    var luminanceReduced = false
    private var started = false
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var timer: DispatchSourceTimer?
    private let locationManager = CLLocationManager()
    private var collected = Set<String>()
    private var hrBeforeStart = 0
    private var hrTotal = 0
    private var activityStarted = false
    private var paused = false
    private var tickNo = 0
    private var lastTick: Date?
    private var stats: [String: TickStats] = [:]
    private var locationsReceived = 0
    private var locationsInserted = 0
    private var recovering = false
    private var recoverLocations: [CLLocation] = []
    private var runId = ""

    // MARK: launch

    func startOnce() {
        guard !started else { return }
        started = true
        let defaults = UserDefaults.standard
        runId = defaults.string(forKey: "S6RunId") ?? defaults.string(forKey: "S6RunIdStored") ?? ""
        refreshAuth()
        if defaults.bool(forKey: "S6RequestAuth") { requestAuth() }
        switch defaults.string(forKey: "S6Scenario") ?? "" {
        case "workout":
            runWorkoutScenario()
        case "recover":
            // The system may already have called handleActiveWorkoutRecovery.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.recover(source: "launch") }
        default:
            break
        }
    }

    // MARK: authorization

    func refreshAuth() {
        guard HKHealthStore.isHealthDataAvailable() else {
            setAuth("unavailable")
            return
        }
        var all = true
        var parts: [String] = []
        for (name, type) in Types.named {
            let status = store.authorizationStatus(for: type)
            if status != .sharingAuthorized { all = false }
            parts.append("\(name):\(authName(status))")
        }
        Out.result("auth_share", parts.joined(separator: ","))
        let workout = authName(store.authorizationStatus(for: Types.workout))
        setAuth(all ? "sharingAuthorized" : (workout == "sharingAuthorized" ? "partial" : workout))
    }

    private func setAuth(_ value: String) {
        DispatchQueue.main.async {
            self.authStatus = value
            Out.line("S6 STATUS \(value)")
        }
    }

    func requestAuth() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        store.getRequestStatusForAuthorization(toShare: Types.share, read: Types.read) { status, error in
            Out.result("auth_request_status_before", "\(status.rawValue) error=\(errText(error))")
        }
        store.requestAuthorization(toShare: Types.share, read: Types.read) { ok, error in
            Out.result("auth_request", "\(ok ? "ok" : "failed") error=\(errText(error))")
            DispatchQueue.main.async { self.refreshAuth() }
        }
    }

    // MARK: workout scenario

    private func runWorkoutScenario() {
        guard store.authorizationStatus(for: Types.workout) == .sharingAuthorized else {
            Out.phase("abort_not_authorized")
            return
        }
        if runId.isEmpty { runId = UUID().uuidString }
        UserDefaults.standard.set(runId, forKey: "S6RunIdStored")
        UserDefaults.standard.synchronize()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.requestWhenInUseAuthorization()
        let config = HKWorkoutConfiguration()
        config.activityType = .soccer
        config.locationType = .outdoor
        let newSession: HKWorkoutSession
        do {
            newSession = try HKWorkoutSession(healthStore: store, configuration: config)
        } catch {
            Out.result("session_create", "error \(short(error))")
            Out.phase("abort_session")
            return
        }
        let newBuilder = newSession.associatedWorkoutBuilder()
        newBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
        newSession.delegate = self
        newBuilder.delegate = self
        session = newSession
        builder = newBuilder
        routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        Out.result("session_create", "ok activity=soccer")
        let typesToCollect = newBuilder.dataSource?.typesToCollect ?? []
        Out.result("datasource_types_to_collect", typesToCollect.map { shortId($0) }.sorted().joined(separator: ","))
        startHeartRateQuery(from: Date().addingTimeInterval(-2))
        newSession.prepare()
        Out.phase("prepared")
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { self.beginActivity() }
    }

    private func startHeartRateQuery(from start: Date) {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        let query = HKAnchoredObjectQuery(
            type: Types.heartRate, predicate: predicate, anchor: nil, limit: HKObjectQueryNoLimit
        ) { _, samples, _, _, error in
            self.onHeartRate(samples?.count ?? 0, error)
        }
        query.updateHandler = { _, samples, _, _, error in
            self.onHeartRate(samples?.count ?? 0, error)
        }
        store.execute(query)
    }

    private func onHeartRate(_ count: Int, _ error: Error?) {
        DispatchQueue.main.async {
            if let error { Out.line("S6 NOTE hr_query_error=\(short(error))") }
            if !self.activityStarted { self.hrBeforeStart += count }
            self.hrTotal += count
        }
    }

    private func beginActivity() {
        guard let session, let builder else { return }
        Out.result("hr_samples_before_start", hrBeforeStart > 0 ? "yes count=\(hrBeforeStart)" : "no")
        Out.result("session_state_before_start", stateName(session.state))
        activityStarted = true
        let start = Date()
        session.startActivity(with: start)
        builder.beginCollection(withStart: start) { ok, error in
            Out.result("begin_collection", ok ? "ok" : "error \(errText(error))")
        }
        locationManager.startUpdatingLocation()
        startTimer()
        Out.phase("running")
        DispatchQueue.main.asyncAfter(deadline: .now() + 75) { self.pauseSession() }
    }

    private func pauseSession() {
        session?.pause()
        paused = true
        Out.phase("paused")
        DispatchQueue.main.asyncAfter(deadline: .now() + 150) { self.report() }
    }

    private func report() {
        Out.result("builder_types", collected.sorted().joined(separator: ","))
        Out.result("basal_energy_collected", collected.contains(shortId(Types.basal)) ? "yes" : "no")
        for key in stats.keys.sorted() {
            let s = stats[key] ?? TickStats()
            Out.result("timer_\(key)", "ticks=\(s.ticks) max_gap_ms=\(Int(s.maxGap * 1000)) haptic_calls=\(s.haptics)")
        }
        Out.result("hr_samples_total", "\(hrTotal)")
        Out.result("locations_received", "\(locationsReceived)")
        Out.result("route_points_inserted_before_kill", "\(locationsInserted)")
        for (name, type) in [("hr", Types.heartRate), ("active", Types.active),
                             ("basal", Types.basal), ("distance", Types.distance)] {
            let stat = builder?.statistics(for: type)
            let present = stat?.sumQuantity() != nil || stat?.mostRecentQuantity() != nil
            Out.result("builder_statistic_\(name)", present ? "present" : "absent")
        }
        Out.result("builder_elapsed_s", "\(Int(builder?.elapsedTime ?? -1))")
        Out.result("session_state_before_kill", session.map { stateName($0.state) } ?? "none")
        Out.phase("ready_to_kill")
    }

    // MARK: 1 Hz timer and haptics

    private func startTimer() {
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 1, repeating: 1.0, leeway: .milliseconds(50))
        source.setEventHandler { self.tick() }
        source.resume()
        timer = source
    }

    private func tick() {
        let now = Date()
        let gap = lastTick.map { now.timeIntervalSince($0) } ?? 1
        lastTick = now
        let state = WKApplication.shared().applicationState
        let stateText = state == .active ? "active" : (state == .inactive ? "inactive" : "background")
        let away = state != .active || luminanceReduced
        let key = (paused ? "paused" : "running") + (away ? "_away" : "_front")
        var s = stats[key] ?? TickStats()
        s.ticks += 1
        s.maxGap = max(s.maxGap, gap)
        tickNo += 1
        if tickNo % 5 == 0 {
            WKInterfaceDevice.current().play(.click)
            s.haptics += 1
        }
        stats[key] = s
        tickCount = tickNo
        Out.line("S6 TICK \(tickNo) state=\(stateText) lum=\(luminanceReduced ? 1 : 0) paused=\(paused ? 1 : 0) gap_ms=\(Int(gap * 1000))")
    }

    func setLuminance(_ reduced: Bool) {
        luminanceReduced = reduced
        Out.line("S6 NOTE luminance_reduced=\(reduced ? 1 : 0)")
    }

    // MARK: recovery and finish

    func recover(source: String) {
        DispatchQueue.main.async {
            guard !self.recovering else {
                Out.line("S6 NOTE recover_skipped source=\(source) (already recovering)")
                return
            }
            self.recovering = true
            Out.result("recover_source", source)
            self.store.recoverActiveWorkoutSession { recovered, error in
                DispatchQueue.main.async { self.onRecovered(recovered, error) }
            }
        }
    }

    private func onRecovered(_ recovered: HKWorkoutSession?, _ error: Error?) {
        guard let recovered else {
            Out.result("recover_session", "none error=\(errText(error))")
            Out.phase("recover_failed")
            return
        }
        session = recovered
        recovered.delegate = self
        let recoveredBuilder = recovered.associatedWorkoutBuilder()
        recoveredBuilder.delegate = self
        builder = recoveredBuilder
        Out.result("recover_session", "ok state=\(stateName(recovered.state)) activity=\(recovered.workoutConfiguration.activityType == .soccer ? "soccer" : "other")")
        Out.result("recover_builder_start", recoveredBuilder.startDate != nil ? "present" : "absent")
        Out.result("recover_builder_elapsed_s", "\(Int(recoveredBuilder.elapsedTime))")
        Out.result("recover_builder_datasource", recoveredBuilder.dataSource != nil ? "present" : "absent")
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.startUpdatingLocation()
        Out.phase("recovered")
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { self.endRecovered() }
    }

    private func endRecovered() {
        guard let session, let builder else { return }
        let now = Date()
        var events = [HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: now, duration: 0), metadata: nil)]
        if let start = builder.startDate, start < now {
            events.append(HKWorkoutEvent(type: .segment, dateInterval: DateInterval(start: start, end: now), metadata: nil))
        }
        builder.addWorkoutEvents(events) { ok, error in
            Out.result("add_events", ok ? "ok count=\(events.count)" : "error \(errText(error))")
            DispatchQueue.main.async {
                Out.phase("ending")
                session.end()
            }
        }
    }

    private func finishAfterEnd() {
        guard let builder else { return }
        builder.endCollection(withEnd: Date()) { ok, error in
            Out.result("end_collection", ok ? "ok" : "error \(errText(error))")
            builder.addMetadata(["S6RunId": self.runId]) { ok, error in
                Out.result("add_metadata", ok ? "ok" : "error \(errText(error))")
                builder.finishWorkout { workout, error in
                    DispatchQueue.main.async { self.afterFinish(workout, error) }
                }
            }
        }
    }

    private func afterFinish(_ workout: HKWorkout?, _ error: Error?) {
        guard let workout else {
            Out.result("finish_workout", "error \(errText(error))")
            Out.phase("done")
            return
        }
        Out.result("finish_workout", "ok")
        let routeAfter = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        routeBuilder = routeAfter
        let points = recoverLocations
        Out.result("route_points_after_recovery", "\(points.count)")
        let finishRoute = {
            routeAfter.finishRoute(with: workout, metadata: nil) { route, error in
                Out.result("finish_route", route != nil ? "ok" : "error \(errText(error))")
                DispatchQueue.main.async { self.queryWorkout() }
            }
        }
        if points.isEmpty {
            finishRoute()
        } else {
            routeAfter.insertRouteData(points) { ok, error in
                Out.result("insert_route_after_recovery", ok ? "ok" : "error \(errText(error))")
                finishRoute()
            }
        }
    }

    private func queryWorkout() {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: "S6RunId", allowedValues: [runId])
        let query = HKSampleQuery(sampleType: Types.workout, predicate: predicate, limit: 10, sortDescriptors: nil) { _, samples, error in
            let workouts = (samples as? [HKWorkout]) ?? []
            Out.result("query_workouts_found", "\(workouts.count) error=\(errText(error))")
            guard let workout = workouts.first else {
                Out.phase("done")
                return
            }
            let type = workout.workoutActivityType
            Out.result("query_activity_type", type == .soccer ? "soccer" : "other(\(type.rawValue))")
            Out.result("query_duration_s", "\(Int(workout.duration))")
            let events = workout.workoutEvents ?? []
            func count(_ t: HKWorkoutEventType) -> Int { events.filter { $0.type == t }.count }
            Out.result("query_events", "lap=\(count(.lap)) segment=\(count(.segment)) pause=\(count(.pause)) resume=\(count(.resume)) total=\(events.count)")
            Out.result("query_statistics", workout.allStatistics.keys.map { shortId($0) }.sorted().joined(separator: ","))
            Out.result("query_metadata_runid", (workout.metadata?["S6RunId"] as? String) == self.runId ? "match" : "missing")
            let routeQuery = HKSampleQuery(
                sampleType: Types.route, predicate: HKQuery.predicateForObjects(from: workout),
                limit: 10, sortDescriptors: nil
            ) { _, routes, error in
                Out.result("query_routes", "\(routes?.count ?? 0) error=\(errText(error))")
                UserDefaults.standard.removeObject(forKey: "S6RunIdStored")
                Out.phase("done")
            }
            self.store.execute(routeQuery)
        }
        store.execute(query)
    }

    // MARK: HKWorkoutSessionDelegate

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        Out.line("S6 SESSION \(stateName(fromState))->\(stateName(toState))")
        DispatchQueue.main.async {
            if toState == .paused { self.paused = true }
            if toState == .ended && self.recovering { self.finishAfterEnd() }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Out.result("session_error", short(error))
    }

    // MARK: HKLiveWorkoutBuilderDelegate

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let ids = collectedTypes.map { shortId($0) }
        DispatchQueue.main.async {
            for id in ids where !self.collected.contains(id) {
                self.collected.insert(id)
                Out.line("S6 NOTE builder_type_first=\(id) tick=\(self.tickNo)")
            }
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let good = locations.filter { $0.horizontalAccuracy >= 0 }
        DispatchQueue.main.async {
            self.locationsReceived += good.count
            if self.recovering {
                self.recoverLocations.append(contentsOf: good)
            } else if self.activityStarted, let routeBuilder = self.routeBuilder, !good.isEmpty {
                self.locationsInserted += good.count
                routeBuilder.insertRouteData(good) { ok, error in
                    if !ok { Out.line("S6 NOTE route_insert_error=\(errText(error))") }
                }
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Out.result("location_auth", "\(manager.authorizationStatus.rawValue)")
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Out.line("S6 NOTE location_error=\(short(error))")
    }
}

final class AppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Out.line("S6 NOTE launched scenario=\(UserDefaults.standard.string(forKey: "S6Scenario") ?? "none")")
    }

    func handleActiveWorkoutRecovery() {
        Out.result("recovery_delegate_called", "yes")
        Spike.shared.recover(source: "delegate")
    }
}

struct PrimaryShortcut: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 11.0, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}

struct ContentView: View {
    @ObservedObject private var spike = Spike.shared
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        VStack(spacing: 4) {
            Text("S6 workout")
            Text(spike.authStatus).font(.footnote).accessibilityIdentifier("authStatus")
            Text("\(spike.phaseLabel) \(spike.tickCount)").font(.footnote)
            Button("Request") { spike.requestAuth() }
            // Zero-opacity button that Double Tap should trigger (design: Primary_Action).
            Button("Primary") { Out.result("double_tap_fired", "yes") }
                .frame(width: 20, height: 10)
                .opacity(0)
                .accessibilityIdentifier("hiddenPrimary")
                .modifier(PrimaryShortcut())
        }
        .onAppear { spike.startOnce() }
        .onChange(of: luminanceReduced) { _, reduced in spike.setLuminance(reduced) }
        .onChange(of: scenePhase) { _, phase in Out.line("S6 NOTE scene_phase=\(phase)") }
    }
}

@main
struct S6WorkoutApp: App {
    @WKApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
