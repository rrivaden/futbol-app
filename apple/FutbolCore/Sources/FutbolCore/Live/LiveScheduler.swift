import Foundation

/// When to send a Live_Status (design "Live match view", Scheduling; Requirements 19.1, 19.2).
/// Port of android/core/src/main/kotlin/futbol/core/live/LiveScheduler.kt. Pure; the watch calls
/// `onLease` for each `open`/`close` message and `poll` after every accepted intent and on every
/// tick.
///
/// - A lease is valid while `now - lastOpen < 30 000` and no `close` came after the last `open`.
///   An `open` while no lease is valid starts a new lease; one while it is valid extends it.
/// - `poll` returns the `seq` to send, or nil. It sends when a Match is in progress (state not
///   PreMatch), the lease is valid, and nothing was sent under this lease yet, or an immediate
///   event happened since the last send, or `now - lastSend >= 10 000`.
/// - Immediate events compare `Snapshot`s with the one of the last send: home or away score, the
///   On pitch flag, the Period or whether it is open (Playing or Paused), the Shootout Kick count,
///   or the state becoming Summary.
/// - `seq` counts from 1 and never resets within one scheduler.
public final class LiveScheduler {
    public static let leaseMs: Int64 = 30_000
    public static let cadenceMs: Int64 = 10_000

    public struct Snapshot: Equatable, Sendable {
        public var state: MatchState.Id
        public var home: Int?
        public var away: Int?
        public var onPitch: Bool
        public var period: Int
        public var periodOpen: Bool
        public var kicks: Int

        public init(
            _ state: MatchState.Id, _ home: Int?, _ away: Int?, _ onPitch: Bool, _ period: Int,
            _ periodOpen: Bool, _ kicks: Int
        ) {
            self.state = state
            self.home = home
            self.away = away
            self.onPitch = onPitch
            self.period = period
            self.periodOpen = periodOpen
            self.kicks = kicks
        }

        public static func of(_ c: MatchController) -> Snapshot {
            let st = c.getState()
            return Snapshot(
                st, c.homeScore(), c.awayScore(), st != .paused, c.getPeriod(),
                st == .playing || st == .paused, c.shootoutKicks().count
            )
        }
    }

    private var lastOpenMs: Int64?
    private var closed = false
    private var sentUnderLease = false
    private var lastSendMs: Int64 = 0
    private var lastSent: Snapshot?
    private var seq: Int64 = 0

    public init() {}

    public func leaseValid(_ nowMs: Int64) -> Bool {
        guard let t = lastOpenMs else { return false }
        return !closed && nowMs - t < Self.leaseMs
    }

    public func onLease(_ open: Bool, _ nowMs: Int64) {
        if !open {
            closed = true
            return
        }
        if !leaseValid(nowMs) { sentUnderLease = false }
        lastOpenMs = nowMs
        closed = false
    }

    public func poll(_ snap: Snapshot, _ nowMs: Int64) -> Int64? {
        if snap.state == .preMatch || !leaseValid(nowMs) { return nil }
        let send: Bool
        if !sentUnderLease { send = true } else if let last = lastSent {
            send = Self.immediate(last, snap) || nowMs - lastSendMs >= Self.cadenceMs
        } else { send = true }
        if !send { return nil }
        sentUnderLease = true
        lastSendMs = nowMs
        lastSent = snap
        seq += 1
        return seq
    }

    private static func immediate(_ a: Snapshot, _ b: Snapshot) -> Bool {
        a.home != b.home || a.away != b.away || a.onPitch != b.onPitch || a.period != b.period ||
            a.periodOpen != b.periodOpen || a.kicks != b.kicks ||
            (b.state == .summary && a.state != .summary)
    }
}
