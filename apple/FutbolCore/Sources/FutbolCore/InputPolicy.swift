import Foundation

/// Pure input rules shared by every in-match screen (port of `garmin/source/core/InputPolicy.mc`;
/// design "Input mapping"). The UI translates platform events into these plain values and maps
/// the result to controller calls.
///
/// - Swipe up = next page, swipe down = previous page, cyclic. Left/right never change the page.
/// - Taps return `.none` while locked, in every state.
/// - Paused Screen quadrants (integer w/2, h/2): y >= h/2 -> endHalf (the UI confirms first);
///   top-left -> resume; top-right -> stop.
/// - Goals only on the primary Data Page (page 0) in PLAYING with score on.
/// - dismissReminder only in PRE_MATCH (kept for Garmin parity of the tap tables).
/// - Shootout quadrants: x < w/2 -> home, else away; y < h/2 -> scored, else missed.
public enum InputPolicy {
    // endHalf and the kick values are appended last, as on Garmin.
    public enum Action: Int, CaseIterable, Sendable {
        case none, resume, stop, goalHome, goalAway, dismissReminder, endHalf,
             kickHomeScored, kickHomeMissed, kickAwayScored, kickAwayMissed
        static let names = [
            "NONE", "RESUME", "STOP", "GOAL_HOME", "GOAL_AWAY", "DISMISS_REMINDER", "END_HALF",
            "KICK_HOME_SCORED", "KICK_HOME_MISSED", "KICK_AWAY_SCORED", "KICK_AWAY_MISSED",
        ]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    public static let swipeUp = 0
    public static let swipeRight = 1
    public static let swipeDown = 2
    public static let swipeLeft = 3
    public static let primaryPage = 0

    /// Maps a tap at (x, y) on a w x h screen to an action.
    public static func onTap(
        _ state: MatchState.Id, locked: Bool, page: Int, x: Int, y: Int, w: Int, h: Int, scoreOn: Bool
    ) -> Action {
        if locked { return .none }
        switch state {
        case .shootout:
            let home = x < w / 2
            let scored = y < h / 2
            if home { return scored ? .kickHomeScored : .kickHomeMissed }
            return scored ? .kickAwayScored : .kickAwayMissed
        case .paused:
            if y >= h / 2 { return .endHalf }
            return x < w / 2 ? .resume : .stop
        case .playing:
            if scoreOn && page == primaryPage { return x < w / 2 ? .goalHome : .goalAway }
            return .none
        case .preMatch:
            return .dismissReminder
        default:
            return .none
        }
    }

    /// Returns the page index after a swipe. Unchanged while locked, for left/right swipes, or
    /// when pageCount < 2.
    public static func onSwipe(locked: Bool, dir: Int, page: Int, pageCount: Int) -> Int {
        if locked || pageCount < 2 { return page }
        switch dir {
        case swipeUp: return (page + 1) % pageCount
        case swipeDown: return (page - 1 + pageCount) % pageCount
        default: return page
        }
    }

    /// True when back must be swallowed with no action: always while locked, and in PLAYING,
    /// PAUSED, HALFTIME, FULL_TIME and SHOOTOUT.
    public static func onBack(locked: Bool, _ state: MatchState.Id) -> Bool {
        if locked { return true }
        return state == .playing || state == .paused || state == .halftime || state == .fullTime || state == .shootout
    }

    /// True when an input with no mapping must be swallowed: every state except PRE_MATCH.
    public static func consumesUnmapped(_ state: MatchState.Id) -> Bool { state != .preMatch }
}
