import FutbolCore
/// Outcome of one FIT_Import (phase 9 plan 9.31; Android `ImportResult.kt`).
enum ImportResult: Equatable, Sendable {
    /// Stored as Match `id`; `replaced` when a Match with the same `fitActivityId` was overwritten.
    case imported(id: String, replaced: Bool)
    /// "Not a Futbol activity" (Requirement 21.4).
    case notFutbol
    /// "Import failed"; `reason` is a token for the W log only (Requirement 15.4).
    case failed(String)

    /// Toast text, or nil when the import succeeded (the app opens the Match instead).
    var toastText: String? {
        switch self {
        case .imported: return nil
        case .notFutbol: return Strings.text("NotFutbolActivity")
        case .failed: return Strings.text("ImportFailed")
        }
    }
}
