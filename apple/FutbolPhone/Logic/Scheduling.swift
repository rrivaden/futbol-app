import Foundation
/// Delayed work on the main actor (the 2 s reply retry of `PendingReplies`). Tests inject a
/// manual scheduler so they never wait.
@MainActor
protocol Scheduling: AnyObject {
    func after(_ ms: Int64, _ block: @escaping @MainActor @Sendable () -> Void)
}
/// `Task.sleep` on the main actor.
@MainActor
final class MainScheduler: Scheduling {
    func after(_ ms: Int64, _ block: @escaping @MainActor @Sendable () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, ms)) * 1_000_000)
            block()
        }
    }
}
