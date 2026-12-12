import Foundation

/// Team score tracking, ported from garmin/source/core/ScoreTracker.mc (Req 12.2-12.4).
/// Goals are an ordered history (true = home) so `undo` removes the most recent goal of either
/// side. Each side is capped at `maxGoals` (FIT uint8); `addGoal` at the cap is a no-op.
public final class ScoreTracker {
    public static let maxGoals = 255

    private var history: [Bool] = []
    private var homeGoals = 0
    private var awayGoals = 0

    public init() {}

    /// Adds one goal to home (true) or away (false). Ignored at the per-side cap.
    public func addGoal(_ home: Bool) {
        if home {
            if homeGoals >= Self.maxGoals { return }
            homeGoals += 1
        } else {
            if awayGoals >= Self.maxGoals { return }
            awayGoals += 1
        }
        history.append(home)
    }

    /// Removes the most recent goal. False and no change if empty.
    @discardableResult
    public func undo() -> Bool {
        guard let last = history.popLast() else { return false }
        if last { homeGoals -= 1 } else { awayGoals -= 1 }
        return true
    }

    public func home() -> Int { homeGoals }
    public func away() -> Int { awayGoals }
}
