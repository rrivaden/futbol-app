import Foundation

/// Core match state ids and transition guards (port of `garmin/source/core/MatchState.mc`).
/// Enums keep the Garmin declaration order so ordinal-based test ports stay valid; values added
/// by the new platforms (`EndReason.lost`) are appended after the existing ones. Overlays
/// (Match Menu, confirmations, Settings, pickers) are not states.
public enum MatchState {
    // fullTime and shootout are appended so the existing values do not shift.
    public enum Id: Int, CaseIterable, Sendable {
        case preMatch, playing, paused, halftime, summary, saveMenu, fullTime, shootout
        static let names = ["PRE_MATCH", "PLAYING", "PAUSED", "HALFTIME", "SUMMARY", "SAVE_MENU", "FULL_TIME", "SHOOTOUT"]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    // endedAtHalftime: Resume returns to Halftime. endedAtShootout: Resume returns to the Shootout.
    // lost (new platforms only): the platform ended the workout; Save and Discard only, no Resume.
    public enum EndReason: Int, CaseIterable, Sendable {
        case stopped, finished, endedAtHalftime, endedAtShootout, lost
        static let names = ["STOPPED", "FINISHED", "ENDED_AT_HALFTIME", "ENDED_AT_SHOOTOUT", "LOST"]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    public enum Intent: Int, CaseIterable, Sendable {
        case button, resumeTap, stopTap, endHalf, summaryDone, save, discard, resume, goal, undo, endMatch,
             extraTime, penalties, kick, undoKick, endShootout
        static let names = [
            "BUTTON", "RESUME_TAP", "STOP_TAP", "END_HALF", "SUMMARY_DONE", "SAVE", "DISCARD", "RESUME",
            "GOAL", "UNDO", "END_MATCH", "EXTRA_TIME", "PENALTIES", "KICK", "UNDO_KICK", "END_SHOOTOUT",
        ]
        public var garminName: String { Self.names[rawValue] }
        public init?(garminName: String) {
            guard let i = Self.names.firstIndex(of: garminName) else { return nil }
            self.init(rawValue: i)
        }
    }

    /// True when intent `i` has a transition (or, for goal/undo, an in-state action) from state
    /// `s` in the state diagram:
    ///   button       PreMatch, Playing, Paused, Halftime, Summary
    ///   resumeTap, stopTap  Paused
    ///   endHalf, goal, undo  Playing|Paused
    ///   summaryDone  Summary
    ///   endMatch     Halftime, FullTime
    ///   extraTime, penalties  FullTime
    ///   kick, undoKick, endShootout  Shootout
    ///   save, discard, resume  SaveMenu (resume not while `endReason` is lost)
    public static func allows(_ s: Id, _ i: Intent, endReason: EndReason? = nil) -> Bool {
        switch i {
        case .button: return s == .preMatch || s == .playing || s == .paused || s == .halftime || s == .summary
        case .resumeTap, .stopTap: return s == .paused
        case .endHalf, .goal, .undo: return s == .playing || s == .paused
        case .summaryDone: return s == .summary
        case .endMatch: return s == .halftime || s == .fullTime
        case .extraTime, .penalties: return s == .fullTime
        case .kick, .undoKick, .endShootout: return s == .shootout
        case .save, .discard: return s == .saveMenu
        case .resume: return s == .saveMenu && endReason != .lost
        }
    }

    /// True when `period` is the last regulation half for `numPeriods`.
    public static func isLastPeriod(_ period: Int, _ numPeriods: Int) -> Bool {
        Periods.isLastRegulation(period, numPeriods)
    }
}
