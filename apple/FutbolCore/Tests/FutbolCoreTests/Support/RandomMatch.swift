import Foundation
@testable import FutbolCore

/// Random Match driver for the new property tests (P2, P3, P6, P7): each step advances time by a
/// random amount in 1 s ticks (with random metrics) and applies one random intent, including
/// settings changes and, with `lost`, `onRecorderLost`. Returns the name of the intent.
struct RandomMatch {
    static let intents = [
        "button", "resumeTap", "stopTap", "endHalf", "endMatch", "fullTimeEnd", "extraTime", "penalties",
        "kick", "undoKick", "endShootout", "summaryDone", "resume", "goal", "undoGoal", "lock", "unlock",
        "halfLen", "etLen", "numPeriods", "knockout", "position", "maxHr",
    ]

    /// Sets random metrics on `met` (HR 60..200 or nil, speed 0..9 m/s, growing distance).
    static func metrics(_ met: FakeMetrics, _ rng: Prng) {
        met.hr = rng.intIn(0, 9) == 0 ? nil : rng.intIn(60, 200)
        met.speedMps = Double(rng.intIn(0, 90)) / 10
        met.distanceM = (met.distanceM ?? 0) + Double(rng.intIn(0, 8))
        met.calories = (met.calories ?? 0) + rng.intIn(0, 2)
    }

    /// Advances `ms` in 1 s ticks.
    static func advance(_ r: ControllerRig, _ rng: Prng, _ ms: Int64) {
        var left = ms
        while left > 0 {
            let step: Int64 = left >= 1000 ? 1000 : left
            r.time.advance(step)
            metrics(r.met, rng)
            r.ctl.tick()
            left -= step
        }
    }

    /// One random step: time, then an intent (biased towards the state's useful intents).
    @discardableResult
    static func step(_ r: ControllerRig, _ rng: Prng, lost: Bool = false) -> String {
        let c = r.ctl
        let st = c.getState()
        let longStep = rng.intIn(0, 4) == 0
        advance(r, rng, Int64(longStep ? rng.intIn(60, 50 * 60) * 1000 : rng.intIn(0, 30) * 1000))
        if lost && rng.intIn(0, 30) == 0 {
            c.onRecorderLost()
            return "recorderLost"
        }
        var op = rng.pick(intents)
        // Make progress more likely: in Playing end the half once it is due.
        if st == .playing && c.endHalfDue() && rng.bool() { op = "endHalf" }
        if st == .shootout && rng.intIn(0, 2) > 0 { op = rng.bool() ? "kick" : "endShootout" }
        switch op {
        case "button": c.onButton()
        case "resumeTap": c.onResumeTapped()
        case "stopTap": c.onStopTapped()
        case "endHalf": c.onEndHalfConfirmed()
        case "endMatch": c.onEndMatchConfirmed()
        case "fullTimeEnd": c.onFullTimeEndMatch()
        case "extraTime": c.onExtraTimeChosen()
        case "penalties": c.onPenaltiesChosen()
        case "kick": c.onKick(rng.bool(), rng.bool())
        case "undoKick": c.onUndoKick()
        case "endShootout": c.onEndShootoutConfirmed()
        case "summaryDone": c.onSummaryDone()
        case "resume": c.onResumeChosen()
        case "goal": c.onGoal(rng.bool())
        case "undoGoal": c.onUndoGoal()
        case "lock": c.setLocked(true)
        case "unlock": c.setLocked(false)
        case "halfLen": c.applyHalfLength(.int(Int32(rng.intIn(1, 60))))
        case "etLen": c.applyEtLength(.int(Int32(rng.intIn(1, 30))))
        case "numPeriods": c.applyNumPeriods(.int(Int32(rng.intIn(1, 4))))
        case "knockout": c.applyKnockout(.bool(rng.bool()))
        case "position": c.applyPosition(.int(Int32(rng.intIn(0, 4))))
        default: c.applyMaxHr(rng.bool() ? nil : .int(Int32(rng.intIn(100, 230))))
        }
        return op
    }

    /// Drives a new Match from PreMatch into a random reachable in-Match state.
    static func kickoff(_ r: ControllerRig, _ rng: Prng) {
        if rng.bool() { r.ctl.applyKnockout(.bool(true)) }
        if rng.intIn(0, 3) == 0 { r.ctl.applyScoreEnabled(.bool(false)) }
        r.ctl.applyHalfLength(.int(Int32(rng.intIn(1, 45))))
        r.ctl.onButton()
    }
}
