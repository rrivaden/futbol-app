import WatchKit

/// `WKApplicationDelegate` (design "watchOS app"): after a crash watchOS relaunches the app for
/// its running workout and calls `handleActiveWorkoutRecovery()`; the backend then calls
/// `HKHealthStore.recoverActiveWorkoutSession` and hands the session to the launch recovery,
/// which assigns a new `HKLiveWorkoutDataSource` before collecting (S6). The automatic relaunch
/// after a kill stays on the real-watch checklist.
final class AppDelegate: NSObject, WKApplicationDelegate {
    func handleActiveWorkoutRecovery() {
        MainActor.assumeIsolated {
            AppServices.shared.systemRequestedRecovery()
        }
    }
}
