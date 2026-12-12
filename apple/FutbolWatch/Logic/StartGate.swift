import Foundation

/// `HKAuthorizationStatus` as a local enum, so the gate is testable without HealthKit.
enum HealthAuthStatus: Equatable, Sendable, CaseIterable {
    case notDetermined, sharingDenied, sharingAuthorized
}

/// HealthKit authorization as the gate sees it (`Platform/HKAuthorizer`).
@MainActor
protocol HealthAuthorizing: AnyObject {
    /// `authorizationStatus(for: .workoutType())`.
    func workoutStatus() -> HealthAuthStatus
    /// `requestAuthorization` with the `HKRecorder` types; no sheet when the user already chose.
    func requestAuthorization()
}

/// Apple `StartGate` (design "Start gate"): `healthAccess` unless sharing workouts is
/// authorized. `MatchHost` applies the UI rule (`starting` flag, toast on a block, `onButton`
/// only if still PreMatch); the "Health access needed" toast tap calls `requestAccess()`.
@MainActor
final class StartGate: StartGating {
    private let auth: HealthAuthorizing

    init(auth: HealthAuthorizing) {
        self.auth = auth
    }

    func check() async -> StartBlock? {
        auth.workoutStatus() == .sharingAuthorized ? nil : .healthAccess
    }

    func requestAccess() { auth.requestAuthorization() }
}
