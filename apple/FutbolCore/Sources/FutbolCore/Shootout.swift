import Foundation

/// Penalty Shootout, ported from garmin/source/core/Shootout.mc (Req 5.5-5.8, 5.12, 5.13, 6.8).
/// Kicks are kept in Kick order, each entry teamAwayBit (away) | scoredBit (scored); the
/// counters stay in step with the list.
public final class Shootout {
    /// Per team (Req 5.7).
    public static let maxKicks = 30
    private static let teamAwayBit = 1
    private static let scoredBit = 2

    public enum Winner: Int, CaseIterable, Sendable {
        case none, home, away
        static let names = ["NONE", "HOME", "AWAY"]
        public var garminName: String { Self.names[rawValue] }
    }

    /// One Kick in the order taken (Match_Record builder input).
    public struct Kick: Equatable, Sendable {
        public var home: Bool
        public var scored: Bool
        public init(home: Bool, scored: Bool) {
            self.home = home
            self.scored = scored
        }
    }

    private var kicks: [Int] = []
    private var kh = 0
    private var ka = 0
    private var sh = 0
    private var sa = 0

    public init() {}

    /// Appends a Kick. False (no change) if that team already has maxKicks. Any order.
    @discardableResult
    public func add(_ home: Bool, _ scored: Bool) -> Bool {
        if home {
            if kh >= Self.maxKicks { return false }
            kh += 1
            if scored { sh += 1 }
        } else {
            if ka >= Self.maxKicks { return false }
            ka += 1
            if scored { sa += 1 }
        }
        kicks.append((home ? 0 : Self.teamAwayBit) | (scored ? Self.scoredBit : 0))
        return true
    }

    /// Removes the most recent Kick of either team; false if none (Req 5.5, 5.6).
    @discardableResult
    public func undo() -> Bool {
        guard let last = kicks.popLast() else { return false }
        let scored = (last & Self.scoredBit) != 0
        if (last & Self.teamAwayBit) == 0 {
            kh -= 1
            if scored { sh -= 1 }
        } else {
            ka -= 1
            if scored { sa -= 1 }
        }
        return true
    }

    /// Kicks taken by the team.
    public func kicks(_ home: Bool) -> Int { home ? kh : ka }

    /// Scored Kicks of the team.
    public func score(_ home: Bool) -> Int { home ? sh : sa }

    /// All Kicks of both teams.
    public func size() -> Int { kicks.count }

    /// Every Kick of both teams in the order taken.
    public func kicksInOrder() -> [Kick] {
        kicks.map { Kick(home: ($0 & Self.teamAwayBit) == 0, scored: ($0 & Self.scoredBit) != 0) }
    }

    /// i-th Kick of the team (0-based): true scored, false missed or absent.
    public func kickAt(_ home: Bool, _ i: Int) -> Bool {
        let team = home ? 0 : Self.teamAwayBit
        var seen = 0
        for e in kicks where (e & Self.teamAwayBit) == team {
            if seen == i { return (e & Self.scoredBit) != 0 }
            seen += 1
        }
        return false
    }

    /// Decided (Req 6.8): within the first 5 Kicks per team, once the other side cannot catch
    /// up with its remaining Kicks; after that (sudden death) once both took the same number
    /// and the scores differ.
    public func isDecided() -> Bool {
        if kh <= 5 && ka <= 5 {
            return sh > sa + (5 - ka) || sa > sh + (5 - kh)
        }
        return kh == ka && sh != sa
    }

    /// home or away when decided, none otherwise.
    public func winner() -> Winner {
        if !isDecided() { return .none }
        return sh > sa ? .home : .away
    }
}
