#if DEBUG
import Foundation
import FutbolCore

/// Demo mode (task 8.6, design "Demo mode"), debug builds only:
///
/// - `-FutbolDemo`: the `tour` vector's script plays the screenshot tour Match in under 2
///   minutes (`DemoDriver`).
/// - `-FutbolDemoManual`: the same adapters with no script; each Primary_Action in Playing
///   first jumps the demo clock to the end of the Period, so UI tests reach every end path
///   quickly. Durable files (journal, samples, Outbox) live in `FutbolDemo/` under
///   Application Support, so a relaunch exercises recovery (no session: demo mode has no
///   workout); `-FutbolDemoReset` empties that folder at launch and `-FutbolDemoKnockout`
///   turns Knockout on.
/// - `-FutbolDemoLong` (with `-FutbolDemoManual`, task 10.4): Half Length 45, ET Length 15 and
///   Knockout on in the demo settings, and `DemoFastClock` moves the demo clock, so a UI test
///   plays the long Match of Requirement 16.2 (`LongDemoMatchUITests`).
///
/// Demo mode uses its own in-memory settings with the tour's `store` values, the real
/// `HKRecorder` over `DemoBackend` (no HealthKit), demo metrics from the shared HR and route
/// fixtures and a start gate that never blocks.
enum DemoMode {
    static let scripted = "-FutbolDemo"
    static let manual = "-FutbolDemoManual"
    static let reset = "-FutbolDemoReset"
    /// Knockout on in the demo settings (the UI tests' full-time and Shootout paths).
    static let knockout = "-FutbolDemoKnockout"
    /// The long Match: 2 x 45 + 2 x 15 min settings and the fast demo clock (manual demo only).
    static let long = "-FutbolDemoLong"

    /// The shared files demo mode reads (bundled resources in the app).
    struct Resources {
        var tour: Data?
        var hrCsv: String
        var gpx: String
    }

    /// The demo host, or nil when no demo argument is given.
    @MainActor
    static func makeHost(
        arguments: [String], resources: Resources, dir: URL, alerts: AlertPort, scheduler: Scheduling,
        ticker: Ticking, units: UnitSystem, log: Logger
    ) -> (host: MatchHost, driver: DemoDriver?)? {
        let isScripted = arguments.contains(scripted)
        guard isScripted || arguments.contains(manual) else { return nil }
        let fm = FileManager.default
        if isScripted || arguments.contains(reset) { try? fm.removeItem(at: dir) }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let time = DemoTime(base: MonotonicTime())
        let script = resources.tour.flatMap(DemoScript.parse)
        let metrics = DemoMetrics(
            time: time, hr: DemoMetrics.parseHr(resources.hrCsv), route: DemoMetrics.parseGpx(resources.gpx)
        )
        let store = DemoStore()
        for (k, v) in script?.store ?? [:] { store.values[k] = v }
        if arguments.contains(knockout) { store.values[SettingsModel.keyKnockout] = .bool(true) }
        let isLong = !isScripted && arguments.contains(long)
        if isLong {
            store.values[SettingsModel.keyHalfLen] = .int(45)
            store.values[SettingsModel.keyEtLen] = .int(15)
            store.values[SettingsModel.keyNumPeriods] = .int(2)
            store.values[SettingsModel.keyKnockout] = .bool(true)
        }
        let outbox = Outbox(dir: dir.appendingPathComponent(Outbox.dirName), log: log)
        let samples = SampleLog(dir: dir, log: log, nowMs: { time.nowMs() })
        let journal = FileJournal(dir: dir, log: log, onKickoff: { samples.clear() })
        let backend = DemoBackend(log: log)
        let recorder = HKRecorder(backend: backend, time: time, metrics: nil, outbox: outbox, log: log)
        metrics.startedAtMs = { [weak recorder] in recorder?.startedAtMs }
        var env = WatchEnvironment(
            time: time, metrics: metrics, recorder: recorder, gps: DemoGps(), alerts: alerts, store: store,
            journal: journal, log: log, startGate: OpenGate(), ticker: ticker, units: units, appVersion: "demo"
        )
        env.outbox = outbox
        env.samples = samples
        env.recovery = Recovery(
            journal: journal, backend: backend, recorder: recorder, outbox: outbox, time: time,
            scheduler: scheduler, log: log
        )
        if !isScripted {
            env.beforePrimaryAction = { c in
                if c.getState() == .playing && !c.endHalfDue() {
                    time.jump(c.periodLengthMs() - c.clockMs())
                    c.tick()
                }
            }
        }
        let host = MatchHost(env: env)
        if isLong { DemoFastClock(time: time, scheduler: scheduler, host: host, log: log).start() }
        var driver: DemoDriver?
        if isScripted, let script {
            driver = DemoDriver(script: script, time: time, metrics: metrics, scheduler: scheduler, host: host)
        }
        log.i("DemoMode", isScripted ? "scripted tour" : isLong ? "manual demo, long Match" : "manual demo")
        return (host, driver)
    }
}
#endif
