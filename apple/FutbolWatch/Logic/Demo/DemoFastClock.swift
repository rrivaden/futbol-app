#if DEBUG
import Foundation
import FutbolCore
/// Demo mode `-FutbolDemoLong` (task 10.4, parity G3, Requirement 16.2 demo-mode part): the
/// manual demo with a fast demo clock, so a UI test plays a 2 x 45 + 2 x 15 min Match through the
/// real app. Every `stepMs` of real time it moves the demo clock forward in 1 s steps with one
/// Core tick per step (`ticksPerStep` ticks per main-actor block), as the 1 Hz ticker would over
/// that much Match time, but only while the Match needs time to pass:
///
/// - Playing: up to the end of the Period plus `stoppageMs`, then it waits for the end-half
///   prompt (the manual demo's Primary_Action jump is then a no-op);
/// - Halftime: up to 15 min of regulation halftime, 5 min of an Extra-time break;
/// - every other state: no time passes (Sideline, decisions, Shootout, Summary, Save).
@MainActor
final class DemoFastClock {
    static let stepMs: Int64 = 100
    static let ticksPerStep = 120
    static let stoppageMs: Int64 = 60_000
    static let halftimeMs: Int64 = 15 * 60_000
    static let etBreakMs: Int64 = 5 * 60_000
    private let time: DemoTime
    private let scheduler: Scheduling
    private weak var host: MatchHost?
    private let log: Logger
    /// Ticks this clock made (logged at each state change it sees).
    private(set) var ticks = 0
    private var lastState: MatchState.Id?
    init(time: DemoTime, scheduler: Scheduling, host: MatchHost, log: Logger) {
        self.time = time
        self.scheduler = scheduler
        self.host = host
        self.log = log
    }
    func start() { scheduleNext() }
    private func scheduleNext() {
        scheduler.after(Self.stepMs) { [self] in step() }
    }
    /// True while the demo clock should move in the controller's current state.
    static func wantsTime(_ c: MatchController) -> Bool {
        switch c.getState() {
        case .playing:
            return c.clockMs() < c.periodLengthMs() + stoppageMs
        case .halftime:
            let cap = Periods.breakKind(c.getPeriod(), c.numPeriods()) == .breakHalfTime ? halftimeMs : etBreakMs
            return c.halftimeMs() < cap
        default:
            return false
        }
    }
    private func step() {
        guard let host else { return }
        let c = host.controller
        if c.getState() != lastState {
            lastState = c.getState()
            log.i("DemoFastClock", "state \(c.getState()) period \(c.getPeriod()) after \(ticks) ticks")
        }
        var n = 0
        while n < Self.ticksPerStep && Self.wantsTime(c) {
            time.jump(1000)
            host.tick()
            n += 1
        }
        ticks += n
        scheduleNext()
    }
}
#endif
