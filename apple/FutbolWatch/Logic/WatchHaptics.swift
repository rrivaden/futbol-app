import Foundation
import FutbolCore

/// The `WKHapticType` values the Watch_App plays (Requirement 5.2), kept as a local enum so the
/// mapping is testable without WatchKit.
enum HapticCue: String, Equatable, Sendable {
    case notification, success, click, directionDown, directionUp
}

/// Plays one cue; `Platform/WKHapticPlayer` calls `WKInterfaceDevice.current().play(_:)`.
@MainActor
protocol HapticPlayer: AnyObject, Sendable {
    func play(_ cue: HapticCue)
}

/// `AlertPort` of the Watch_App (Requirement 5.2): end of half `.notification` twice 1.3 s
/// apart, Shootout decided `.success`, goal `.click`, to the Sideline `.directionDown`, On pitch
/// `.directionUp`; the unlock `.click` is `unlock()`, called by `MatchHost` after a hold
/// unlocks. No tones (Requirement 5.3).
@MainActor
final class WatchHaptics: @preconcurrency AlertPort {
    static let secondNotificationMs: Int64 = 1300
    private let player: HapticPlayer
    private let scheduler: Scheduling

    init(player: HapticPlayer, scheduler: Scheduling) {
        self.player = player
        self.scheduler = scheduler
    }

    func endOfHalf() {
        player.play(.notification)
        scheduler.after(Self.secondNotificationMs) { [player] in player.play(.notification) }
    }

    func goalTick() { player.play(.click) }

    func shootoutDecided() { player.play(.success) }

    func sideline(_ on: Bool) { player.play(on ? .directionDown : .directionUp) }

    func unlock() { player.play(.click) }
}
