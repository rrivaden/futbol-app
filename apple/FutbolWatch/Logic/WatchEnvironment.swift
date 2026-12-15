import Foundation
import FutbolCore

/// Platform reasons not to start a Match (design "Start gate"). Apple has only `healthAccess`;
/// the other cases keep the design's names and toasts.
enum StartBlock: Equatable, Sendable {
    case permissions, healthAccess, otherWorkout

    /// Toast text id (Strings_Table).
    var textId: String {
        switch self {
        case .permissions: return "PermissionsNeeded"
        case .healthAccess: return "HealthAccessNeeded"
        case .otherWorkout: return "AnotherWorkout"
        }
    }
}

/// `StartGate` as `MatchHost` sees it: `check()` before `onButton()` on PreMatch, and the
/// "Health access needed" toast tap.
@MainActor
protocol StartGating: AnyObject {
    func check() async -> StartBlock?
    func requestAccess()
}

/// The Watch_App recorder beyond `RecorderPort` (design `HKRecorder` row): the two-phase Save,
/// the lost callback and the record it writes to the Outbox.
@MainActor
protocol RecorderExtras: AnyObject {
    /// Set by `MatchHost`: the platform ended the workout (failure or unexpected end).
    var onLost: (() -> Void)? { get set }
    /// Set by `MatchHost`: the Match_Record of the Match in Summary, with its id.
    var recordSource: (() -> RecordedMatch?)? { get set }
    /// Save phase 1 (async): every HealthKit step and the Outbox write; a retry continues
    /// after the last step that succeeded. `save()` then returns this result.
    func finalize() async -> Bool
}

/// A built Match_Record with its id.
struct RecordedMatch: Equatable, Sendable {
    var id: UUID
    var record: MatchRecord
    var data: Data
}

/// 1 Hz tick source (design "Threading and the tick"): a main-queue `DispatchSourceTimer` in
/// the app, a manual fake in tests.
@MainActor
protocol Ticking: AnyObject {
    var isRunning: Bool { get }
    func start(_ tick: @escaping @MainActor @Sendable () -> Void)
    func stop()
}

/// Everything `MatchHost` is built from: the Core ports and the Watch_App services. The app
/// builds the real one in `Platform/`, demo mode its demo one, tests their fakes.
@MainActor
struct WatchEnvironment {
    var time: TimeSource
    var metrics: MetricsPort
    var recorder: RecorderPort & RecorderExtras
    var gps: GpsPort
    var alerts: AlertPort
    /// The separate unlock `.click` (Requirement 5.2), not an `AlertPort` member.
    var unlockCue: () -> Void = {}
    var store: KeyValueStore
    var journal: JournalPort
    var log: Logger
    var startGate: StartGating
    var ticker: Ticking
    var units: UnitSystem = .metric
    var appVersion: String?
    var outbox: Outbox?
    var samples: SampleLog?
    var recovery: Recovery?
    var sync: WatchSync?
    /// Decision 3 C (task 9.28): with `sync`, `MatchHost` builds `SettingsInbox` (needs
    /// `settingsPendingURL` too) and `LiveSender` and adds them to `sync.extensions`.
    var settingsSession: SettingsSessionLike?
    var settingsPendingURL: URL?
    var liveSession: LiveSessionLike?
    /// Demo mode only (`-FutbolDemoManual`): runs before each Primary_Action (the time jump).
    var beforePrimaryAction: ((MatchController) -> Void)?
}
