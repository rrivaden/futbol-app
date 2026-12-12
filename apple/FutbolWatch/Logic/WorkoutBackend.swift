import Foundation
import FutbolCore

/// What the HealthKit side reports outside a call.
enum BackendEvent: Equatable, Sendable {
    /// `workoutSession(_:didFailWithError:)` or a builder failure.
    case failed(String)
    /// The session reached `.ended`.
    case ended
}

/// The HealthKit operations `HKRecorder` and `Recovery` need, as plain values
/// (`Platform/HKWorkoutBackend` implements them with `HKHealthStore`, `HKWorkoutSession`,
/// `HKLiveWorkoutBuilder`, `HKWorkoutRouteBuilder` and a non-live `HKWorkoutBuilder`).
@MainActor
protocol WorkoutBackend: AnyObject {
    /// Set by `HKRecorder`; delivered on the main actor.
    var onEvent: ((BackendEvent) -> Void)? { get set }

    /// Session and builder for a `.soccer`, `.outdoor` workout, then `prepare()`. False only if
    /// `HKWorkoutSession(healthStore:configuration:)` throws.
    func createSession() -> Bool
    /// `startActivity(with:)` and `beginCollection(withStart:)`; a failure arrives as `.failed`.
    func begin(atEpochMs: Int64)
    func pause()
    func resume()
    /// `addWorkoutEvents([.lap at the time])`.
    func addLap(atEpochMs: Int64)
    /// One accepted point for the route builder.
    func addRoute(_ p: RoutePoint)

    // Save phase 1 steps (`HKRecorder.finalize`), each retried until it succeeds.
    func addSegments(_ s: [HealthSegment]) async -> Bool
    func addMetadata(_ m: [String: HealthValue]) async -> Bool
    /// `session.end()`.
    func end()
    func endCollection(atEpochMs: Int64) async -> Bool
    func finishWorkout() async -> Bool
    /// `routeBuilder.finishRoute(with:metadata:)` for the finished workout.
    func finishRoute() async -> Bool
    /// True while the live builder can still finish a workout (after a failure it may not).
    var builderUsable: Bool { get }

    /// `end()` and `discardWorkout()`.
    func discard()
    /// Forgets the session objects after Save or Discard.
    func close()

    // Recovery.
    /// `HKHealthStore.recoverActiveWorkoutSession`, or the session `AppDelegate` was handed;
    /// on success the backend owns it and has given the recovered builder a new
    /// `HKLiveWorkoutDataSource` (S6). `done(true)` only for an adopted session.
    func recoverActiveSession(_ done: @escaping @MainActor (Bool) -> Void)
    /// Ends and discards a session that arrived after recovery chose the no-session path.
    func discardLateSession()
    /// A query for a workout with metadata `FutbolMatchId` = `matchId`.
    func workoutExists(matchId: String) async -> Bool?
    /// Saves a workout with a non-live `HKWorkoutBuilder`: the record's HR, distance and route
    /// samples, its segments, `.lap` events and metadata.
    func saveRecovered(_ r: MatchRecord, segments: [HealthSegment], laps: [Int64], metadata: [String: HealthValue]) async -> Bool
}
