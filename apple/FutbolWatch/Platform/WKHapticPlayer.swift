import WatchKit

/// `HapticPlayer` on `WKInterfaceDevice.current().play(_:)` (Requirement 5.2).
@MainActor
final class WKHapticPlayer: HapticPlayer {
    func play(_ cue: HapticCue) {
        let type: WKHapticType
        switch cue {
        case .notification: type = .notification
        case .success: type = .success
        case .click: type = .click
        case .directionDown: type = .directionDown
        case .directionUp: type = .directionUp
        }
        WKInterfaceDevice.current().play(type)
    }
}
