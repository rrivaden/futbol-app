import Foundation

/// One-shot overlay events (design "Presenters", Parity F5, F16, F26; Property 7), derived from
/// the controller's never-reset counters as Garmin `Toast.halfTimeIfDue` / `Toast.decidedIfDue`
/// do: the last value seen is kept here, and `poll` returns an event only when a counter moved.
/// An overlay never changes Match state; the watch UI shows the events with its own timer.
///
/// - End-of-half banner: once per `alertCount()` change, only if the Match Clock is still at or
///   past the Period Length.
/// - Decided banner: once per `decidedCount()` change, only if the Shootout is still Decided.
/// - Recorder-lost toast (Requirement 4.9): once per `lostCount()` change.
/// - While `deferredPending` the counts stay unseen and nothing is returned, as Garmin's
///   `isPending()` checks.
public final class OverlayEvents {
    public enum ToastKind: Int, CaseIterable, Sendable {
        case ok, error, info
    }

    public enum Event: Equatable, Sendable {
        /// textId is HalfTimeBanner, FullTimeBanner, EtHalfTimeBanner or EndOfEtBanner.
        case endOfHalfBanner(endKind: Periods.EndKind, textId: String, periodLengthMs: Int64)
        /// textId is HomeWinsFormat or AwayWinsFormat, `$1$` = "winnerScore-loserScore".
        case decidedBanner(homeWins: Bool, textId: String, winnerScore: Int, loserScore: Int)
        /// textId is RecorderLost.
        case recorderLostToast(textId: String)
        /// GOAL flash (Garmin `Toast.goal`, pushed by the input handler after a goal tap).
        case goalFlash(home: Bool, homeScore: Int, awayScore: Int, textId: String)
        /// Plain toast after an action result.
        case toast(textId: String, kind: ToastKind)
    }

    private var seenAlerts = 0
    private var seenLost = 0
    private var seenDecided = 0

    public init() {}

    /// Events due since the last call; empty when none.
    public func poll(_ c: MatchController, deferredPending: Bool = false) -> [Event] {
        if deferredPending { return [] }
        var out: [Event] = []
        let a = c.alertCount()
        if a != seenAlerts {
            seenAlerts = a
            let lenMs = c.periodLengthMs()
            if c.clockMs() >= lenMs {
                let kind = Periods.endKind(c.getPeriod(), c.numPeriods())
                out.append(.endOfHalfBanner(endKind: kind, textId: Labels.endTextId(kind, prompt: false), periodLengthMs: lenMs))
            }
        }
        let d = c.decidedCount()
        if d != seenDecided {
            seenDecided = d
            if let sh = c.shootout(), sh.isDecided() {
                let home = sh.winner() == .home
                out.append(.decidedBanner(
                    homeWins: home, textId: home ? "HomeWinsFormat" : "AwayWinsFormat",
                    winnerScore: sh.score(home), loserScore: sh.score(!home)
                ))
            }
        }
        let l = c.lostCount()
        if l != seenLost {
            seenLost = l
            out.append(.recorderLostToast(textId: "RecorderLost"))
        }
        return out
    }

    /// GOAL flash after a goal tap, with the controller's new score (nil: score tracking off).
    public static func goalFlash(_ c: MatchController, home: Bool) -> Event? {
        guard let h = c.homeScore(), let a = c.awayScore() else { return nil }
        return .goalFlash(home: home, homeScore: h, awayScore: a, textId: "GoalFlash")
    }

    /// Toasts after an action result, as the Garmin delegates push them.
    public static func saveResult(_ ok: Bool) -> Event {
        ok ? .toast(textId: "Saved", kind: .ok) : .toast(textId: "SaveFailed", kind: .error)
    }
    public static func discardFailed() -> Event { .toast(textId: "DiscardFailed", kind: .error) }
    public static func cantStart() -> Event { .toast(textId: "CantStart", kind: .error) }
    public static func noGoals() -> Event { .toast(textId: "NoGoals", kind: .info) }
    public static func noKicks() -> Event { .toast(textId: "NoKicks", kind: .info) }
    public static func notSaved() -> Event { .toast(textId: "NotSaved", kind: .error) }

    /// Display text of `e`: the banner or toast text, the decided banner with "4-3" filled in.
    public static func text(_ e: Event) -> String {
        switch e {
        case .endOfHalfBanner(_, let id, _): return Strings.text(id)
        case .decidedBanner(_, let id, let w, let l): return Strings.format(id, "\(w)-\(l)")
        case .recorderLostToast(let id): return Strings.text(id)
        case .goalFlash(_, _, _, let id): return Strings.text(id)
        case .toast(let id, _): return Strings.text(id)
        }
    }

    /// Second line: Period Length for an end-of-half banner, "h-a" for the GOAL flash, else nil.
    public static func subText(_ e: Event) -> String? {
        switch e {
        case .endOfHalfBanner(_, _, let len): return Format.mmss(len)
        case .goalFlash(_, let h, let a, _): return "\(h)-\(a)"
        default: return nil
        }
    }
}
