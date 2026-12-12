import Dispatch
import Foundation

/// The 1 Hz tick: a `DispatchSourceTimer` on the main queue (design "Threading and the tick").
/// During a Match the running `HKWorkoutSession` keeps the process scheduled with the screen
/// off (S6: the timer kept running in Always On).
@MainActor
final class MainQueueTicker: Ticking {
    private var timer: DispatchSourceTimer?

    var isRunning: Bool { timer != nil }

    func start(_ tick: @escaping @MainActor @Sendable () -> Void) {
        if timer != nil { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
        t.setEventHandler {
            MainActor.assumeIsolated { tick() }
        }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
