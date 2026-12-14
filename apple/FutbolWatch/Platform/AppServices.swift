import Foundation
import FutbolCore
import HealthKit

/// Builds the real `WatchEnvironment` once per process and owns what the app and its
/// delegate share (design "watchOS app" components). Demo mode (`-FutbolDemo`,
/// `-FutbolDemoManual`, debug builds only) builds the demo environment instead.
@MainActor
final class AppServices {
    static let shared = AppServices()

    let log: WatchLog
    let host: MatchHost
    let demo: Bool
    private let healthStore: HKHealthStore?
    private let backend: HKWorkoutBackend?
    private let location: CLLocationSource?
    private let authorizer: HKAuthorizer?
    private let wc: WCSessionAdapter?
    private let gate: LocationGate?
    private let metrics: HKMetrics?
    private var launched = false
    #if DEBUG
    private var demoDriver: DemoDriver?
    #endif

    private init() {
        let log = OSLogger.make()
        self.log = log
        let args = ProcessInfo.processInfo.arguments
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        #if DEBUG
        if let made = DemoMode.makeHost(
            arguments: args, resources: Self.demoResources(), dir: base.appendingPathComponent("FutbolDemo"),
            alerts: WatchHaptics(player: WKHapticPlayer(), scheduler: MainScheduler()), scheduler: MainScheduler(),
            ticker: MainQueueTicker(), units: LocaleUnits.current(), log: log
        ) {
            host = made.host
            demoDriver = made.driver
            demo = true
            healthStore = nil
            backend = nil
            location = nil
            authorizer = nil
            wc = nil
            gate = nil
            metrics = nil
            return
        }
        #endif
        demo = false
        let dir = base.appendingPathComponent("Futbol")
        #if DEBUG
        // UI tests: start from no Match, no held records and an empty Outbox (phase 8 Mac
        // cycle 7). A session no Match owns is then ended by recovery (rule 5).
        if args.contains("-FutbolResetState") {
            try? fm.removeItem(at: dir)
            log.i("AppServices", "-FutbolResetState: journal, samples and Outbox removed")
        }
        #endif
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let time = MonotonicTime()
        let store = HKHealthStore()
        let metrics = HKMetrics(time: time, log: log)
        let outbox = Outbox(dir: dir.appendingPathComponent(Outbox.dirName), log: log)
        outbox.cleanUp()
        let samples = SampleLog(dir: dir, log: log, nowMs: { time.nowMs() })
        let journal = FileJournal(dir: dir, log: log, onKickoff: { samples.clear() })
        let shim = HKBuilderDelegateShim(metrics: metrics)
        let backend = HKWorkoutBackend(store: store, builderDelegate: shim, log: log)
        let recorder = HKRecorder(backend: backend, time: time, metrics: metrics, outbox: outbox, log: log)
        let location = CLLocationSource(log: log)
        let gate = LocationGate(metrics: metrics, control: location, log: log)
        location.gate = gate
        gate.routeOpen = { [weak recorder] in
            guard let recorder else { return false }
            return recorder.live && !recorder.lost
        }
        gate.routeSink = { [weak backend] p in backend?.addRoute(p) }
        gate.sampleSink = { p in samples.addRoute(p) }
        metrics.hrSink = { s in samples.addHr(s) }
        let haptics = WatchHaptics(player: WKHapticPlayer(), scheduler: MainScheduler())
        let auth = HKAuthorizer(store: store, log: log)
        let wc = WCSessionAdapter()
        let sync = WatchSync(session: wc, outbox: outbox, log: log)
        wc.sync = sync
        var env = WatchEnvironment(
            time: time, metrics: metrics, recorder: recorder, gps: gate, alerts: haptics,
            unlockCue: { haptics.unlock() }, store: DefaultsStore(), journal: journal, log: log,
            startGate: StartGate(auth: auth), ticker: MainQueueTicker(), units: LocaleUnits.current(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        )
        env.outbox = outbox
        env.samples = samples
        env.recovery = Recovery(
            journal: journal, backend: backend, recorder: recorder, outbox: outbox, time: time,
            scheduler: MainScheduler(), log: log
        )
        env.sync = sync
        env.settingsSession = wc
        env.settingsPendingURL = dir.appendingPathComponent(SettingsPendingStore.fileName)
        env.liveSession = wc
        host = MatchHost(env: env)
        healthStore = store
        self.backend = backend
        self.location = location
        authorizer = auth
        self.wc = wc
        self.gate = gate
        self.metrics = metrics
    }
    /// `WorkoutReadBackTests`: the builder sum, the route sum and the shown distance (m).
    var distanceDiagnostics: (builder: Double?, route: Double?, shown: Double?) {
        (metrics?.builderDistanceM, metrics?.routeDistanceM, metrics?.read().distanceM)
    }

    /// First scene appearance: location updates, recovery, sync, and the HealthKit request on
    /// the first PreMatch (design `HKRecorder` row: requested on first PreMatch and from the toast).
    func launch() {
        if launched { return }
        launched = true
        if demo {
            host.launch()
            #if DEBUG
            demoDriver?.start()
            #endif
            return
        }
        location?.start()
        host.launch()
        let args = ProcessInfo.processInfo.arguments
        var requestAuth = authorizer?.workoutStatus() == .notDetermined
        #if DEBUG
        if args.contains("-FutbolRequestHealthAuth") { requestAuth = true }
        #endif
        if requestAuth { authorizer?.requestAuthorization() }
    }

    #if DEBUG
    /// The bundled shared files (project.yml adds them to the FutbolWatch target).
    private static func demoResources() -> DemoMode.Resources {
        func text(_ name: String, _ ext: String) -> String {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return "" }
            return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        let tour = Bundle.main.url(forResource: "tour", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        return DemoMode.Resources(tour: tour, hrCsv: text("match-hr", "csv"), gpx: text("pitch-loop", "gpx"))
    }
    #endif

    /// `AppDelegate.handleActiveWorkoutRecovery()`.
    func systemRequestedRecovery() {
        backend?.systemRequestedRecovery()
    }

    /// Location fixes the gate has seen so far (`WorkoutReadBackTests` waits for a fresh one).
    var locationFixesSeen: Int { gate?.fixesSeen ?? 0 }
    /// `WorkoutReadBackTests` diagnostics: where the location → route chain stops.
    var routeDiagnostics: String {
        guard let gate, let location, let backend else { return "demo" }
        let routeAuth = healthStore.map { String(describing: $0.authorizationStatus(for: HKSeriesType.workoutRoute()).rawValue) } ?? "-"
        return "\(location.diagnostics); gate fixes seen \(gate.fixesSeen), while enabled \(gate.fixesEnabled), "
            + "valid \(gate.fixesValid), routed \(gate.fixesRouted); \(backend.routeDiagnostics); "
            + "workoutRoute sharing status \(routeAuth)"
    }
    /// Debug label `futbol.debug.healthAuth` (task 8.10 `HealthAuthSetupTest`).
    var healthAuthText: String {
        guard let authorizer else { return "demo" }
        switch authorizer.workoutStatus() {
        case .sharingAuthorized: return "sharingAuthorized"
        case .sharingDenied: return "sharingDenied"
        case .notDetermined: return "notDetermined"
        }
    }
}
