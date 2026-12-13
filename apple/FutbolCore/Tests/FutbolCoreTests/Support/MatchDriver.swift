import Foundation
@testable import FutbolCore

/// Random Match intents for the decision 3 C property tests (Properties 11 to 13). Port of
/// android/core/src/test/kotlin/futbol/core/testfakes/MatchDriver.kt: `next()` draws an `Op`
/// (with its time step and metric values) from the seeded `Prng`, so two rigs given the same ops
/// stay in step; `finishOp` gives the op that moves a Match towards PreMatch (end of half, end of
/// Match, Summary done, Save or Discard). Lock is never used, so every intent the state allows runs.
/// `RandomMatch` draws and applies in one call, which cannot replay the same steps on a second rig.
final class MatchDriver {
    struct Op: Equatable {
        var name: String
        var ms: Int64 = 0
        var home = false
        var scored = false
        /// Metric update applied before the op (sometimes outside 20..250); nil keeps the value.
        var hr: Int?
        var hrNull = false
        var addDistanceM = 0.0
        var distanceNull = false
    }

    private static let names = [
        "tick", "tick", "tick", "button", "goal", "undoGoal", "stopTap", "resumeTap", "endHalf", "endMatch",
        "fullTimeEndMatch", "extraTime", "penalties", "kick", "kick", "undoKick", "endShootout", "summaryDone",
        "resume", "save", "discard",
    ]

    private let rng: Prng

    init(_ rng: Prng) { self.rng = rng }

    func next() -> Op {
        let n = rng.pick(Self.names)
        let hrRoll = rng.intIn(0, 9)
        let distRoll = rng.intIn(0, 9)
        let ms: Int64 = n == "tick" ? Int64(rng.intIn(1, 20)) * 1000 : 0
        let home = rng.bool()
        let scored = rng.bool()
        let hr: Int?
        if hrRoll < 6 {
            hr = rng.intIn(40, 200)
        } else if hrRoll == 8 {
            hr = rng.pick([10, 19, 251, 255])
        } else {
            hr = nil
        }
        let add = distRoll < 6 ? Double(rng.intIn(0, 80)) + Double(rng.intIn(0, 9)) / 10.0 : 0.0
        return Op(
            name: n, ms: ms, home: home, scored: scored, hr: hr, hrNull: hrRoll == 9,
            addDistanceM: add, distanceNull: distRoll == 9
        )
    }

    /// The op that moves `state` towards PreMatch; Save or Discard at random in the Save menu.
    func finishOp(_ state: MatchState.Id) -> Op {
        switch state {
        case .playing, .paused: return Op(name: "endHalf")
        case .halftime, .fullTime: return Op(name: "endMatch")
        case .shootout: return Op(name: "endShootout")
        case .summary: return Op(name: "summaryDone")
        case .saveMenu: return Op(name: rng.bool() ? "save" : "discard")
        case .preMatch: return Op(name: "button")
        }
    }

    /// Runs `op` on `r`: metrics first, then the intent (a tick op advances time in 1 s ticks).
    static func run(_ r: ControllerRig, _ op: Op) {
        if op.hrNull { r.met.hr = nil } else if let hr = op.hr { r.met.hr = hr }
        if op.distanceNull {
            r.met.distanceM = nil
        } else if op.addDistanceM > 0 {
            r.met.distanceM = (r.met.distanceM ?? 0) + op.addDistanceM
        }
        let c = r.ctl
        switch op.name {
        case "tick": r.run(op.ms)
        case "button": c.onButton()
        case "goal": c.onGoal(op.home)
        case "undoGoal": c.onUndoGoal()
        case "stopTap": c.onStopTapped()
        case "resumeTap": c.onResumeTapped()
        case "endHalf": c.onEndHalfConfirmed()
        case "endMatch": c.onEndMatchConfirmed()
        case "fullTimeEndMatch": c.onFullTimeEndMatch()
        case "extraTime": c.onExtraTimeChosen()
        case "penalties": c.onPenaltiesChosen()
        case "kick": c.onKick(op.home, op.scored)
        case "undoKick": c.onUndoKick()
        case "endShootout": c.onEndShootoutConfirmed()
        case "summaryDone": c.onSummaryDone()
        case "resume": c.onResumeChosen()
        case "save": _ = c.onSaveChosen()
        case "discard": _ = c.onDiscardConfirmed()
        default: fatalError("unknown op \(op.name)")
        }
    }
}
