// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP16Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id
private typealias EndReason = MatchState.EndReason

// Port of garmin/test/MatchControllerP16Test.mc.
// Feature: futbol-activity-tracker, Property 16: Score increment and undo
//
// For any sequence of goals and undos, home() and away() equal the counts in the remaining
// history, undo() on an empty history returns false and changes nothing, and the recorder's
// current facts carry the current scores. With score tracking off, taps change nothing and no
// score field is created. A second group of seeds prefills both sides near the 255 cap.
// Same seeds and op table as the Garmin test.
// Re-expressed: a `setSessionFields` push is one `updateFacts` call (`rec.updateFactsCount`);
// `rec.home` / `rec.away` are `rec.facts.home` / `rec.facts.away`; "touched the recorder" is
// a change in the lifecycle log or in updateFactsCount.
// **Validates: Requirements 12.2, 12.3, 12.4, 12.5, 12.7**
final class MatchControllerP16Tests: XCTestCase {
    private static let cap = 255
    private static let iterationsPerTest = 34
    private static let steps = 80
    private static let seed = 160000
    private static let capIterations = 10
    private static let capSteps = 40
    private static let capSeed = 161000

    private final class Model {
        var settingOn: Bool
        var state = Id.preMatch
        var reason: EndReason?
        var period = 0
        var numPeriods = 2
        var endedAtHt = false
        var lockedOn = false
        var history: [Bool]?
        var scoreOnAtStart = false
        var ticks = 0
        var homeCount = 0
        var awayCount = 0
        var capTaps = 0

        init(_ settingOn: Bool) { self.settingOn = settingOn }

        func inSession() -> Bool { state != .preMatch }
        func inPeriod() -> Bool { state == .playing || state == .paused }
        func count(_ side: Bool) -> Int { side ? homeCount : awayCount }
        func home() -> Int? { history == nil ? nil : count(true) }
        func away() -> Int? { history == nil ? nil : count(false) }
        func goalAccepted() -> Bool { history != nil && !lockedOn && inPeriod() }

        func goal(_ side: Bool) -> Bool {
            if count(side) >= MatchControllerP16Tests.cap {
                capTaps += 1
                return false
            }
            history?.append(side)
            if side { homeCount += 1 } else { awayCount += 1 }
            return true
        }

        func undo() -> Bool {
            guard history != nil, inPeriod(), let last = history?.popLast() else { return false }
            if last { homeCount -= 1 } else { awayCount -= 1 }
            return true
        }

        func reset() {
            endedAtHt = false
            state = .preMatch
            reason = nil
            period = 0
            lockedOn = false
            history = nil
            homeCount = 0
            awayCount = 0
        }

        func button() {
            switch state {
            case .preMatch:
                state = .playing
                period = 1
                lockedOn = false
                scoreOnAtStart = settingOn
                history = settingOn ? [] : nil
                homeCount = 0
                awayCount = 0
            case .playing: state = .paused
            case .paused: state = .playing
            case .halftime:
                state = .playing
                period += 1
            case .summary: state = .saveMenu
            default: break
            }
        }

        func resumeTap() {
            if state == .paused && !lockedOn { state = .playing }
        }

        func stopTap() {
            if state == .paused && !lockedOn {
                state = .summary
                reason = .stopped
                lockedOn = false
            }
        }

        func endHalf() {
            if !inPeriod() { return }
            if period < numPeriods {
                state = .halftime
            } else {
                state = .summary
                reason = .finished
                lockedOn = false
            }
        }

        func summaryDone() {
            if state == .summary { state = .saveMenu }
        }

        func endMatch() {
            if state == .halftime {
                state = .summary
                reason = .endedAtHalftime
                lockedOn = false
                endedAtHt = true
            }
        }

        func resumeChosen() {
            if state == .saveMenu && endedAtHt {
                state = .halftime
                reason = nil
                endedAtHt = false
                if numPeriods <= period { numPeriods = period + 1 }
            } else if state == .saveMenu {
                state = .playing
                reason = nil
            }
        }

        func setLocked(_ on: Bool) {
            if !on {
                lockedOn = false
            } else if state == .playing || state == .paused || state == .halftime {
                lockedOn = true
            }
        }
    }

    private func doGoal(_ r: ControllerRig, _ m: Model, _ side: Bool) -> String? {
        let calls = r.rec.calls.count
        let n = r.rec.updateFactsCount
        let t = r.alr.goalTickCount
        let accepted = m.goalAccepted()
        r.ctl.onGoal(side)
        if !accepted {
            if r.rec.calls.count != calls || r.rec.updateFactsCount != n || r.alr.goalTickCount != t {
                return "rejected goal touched recorder or vibrated"
            }
            return nil
        }
        let recorded = m.goal(side)
        let dn = r.rec.updateFactsCount - n
        let dt = r.alr.goalTickCount - t
        if recorded {
            if dn != 1 { return "accepted goal pushed fields \(dn) times" }
            if dt != 1 { return "accepted goal gave \(dt) goalTicks" }
        } else if dn < 0 || dn > 1 || dt < 0 || dt > 1 {
            return "goal at cap pushed \(dn), ticked \(dt)"
        }
        m.ticks += dt
        return nil
    }

    private func doUndo(_ r: ControllerRig, _ m: Model) -> String? {
        let calls = r.rec.calls.count
        let n = r.rec.updateFactsCount
        let t = r.alr.goalTickCount
        let want = m.undo()
        let got = r.ctl.onUndoGoal()
        if got != want { return "undo returned \(got), model \(want)" }
        if r.alr.goalTickCount != t { return "undo vibrated" }
        if want {
            if r.rec.updateFactsCount != n + 1 { return "undo pushed fields \(r.rec.updateFactsCount - n) times" }
        } else if r.rec.calls.count != calls || r.rec.updateFactsCount != n {
            return "rejected undo touched the recorder"
        }
        return nil
    }

    private func step(_ rng: Prng, _ r: ControllerRig, _ m: Model, _ goalBias: Bool) -> String {
        let c = r.ctl
        var k = rng.intIn(0, 41)
        if goalBias && k >= 26 { k = rng.intIn(0, 13) }
        if k >= 40 {
            c.onEndMatchConfirmed()
            m.endMatch()
            return "endMatch"
        } else if k < 10 {
            let side = rng.bool()
            let sideName = side ? "home" : "away"
            if let e = doGoal(r, m, side) { return "!goal \(sideName): \(e)" }
            return "goal \(sideName)"
        } else if k < 14 {
            if let e = doUndo(r, m) { return "!undo: \(e)" }
            return "undo"
        } else if k < 20 {
            if m.state == .preMatch && rng.bool() {
                let on = rng.bool()
                c.applyScoreEnabled(.bool(on))
                m.settingOn = on
            }
            c.onButton()
            m.button()
            return "button"
        } else if k < 21 {
            c.onResumeTapped()
            m.resumeTap()
            return "resumeTap"
        } else if k < 22 {
            c.onStopTapped()
            m.stopTap()
            return "stopTap"
        } else if k < 25 {
            c.onEndHalfConfirmed()
            m.endHalf()
            return "endHalf"
        } else if k < 26 {
            c.onSummaryDone()
            m.summaryDone()
            return "summaryDone"
        } else if k < 28 {
            c.onResumeChosen()
            m.resumeChosen()
            return "resumeChosen"
        } else if k < 29 {
            let sFail = rng.intIn(0, 2) == 0
            let h = m.home()
            let a = m.away()
            let inMenu = m.state == .saveMenu
            r.rec.failSave = sFail
            let saved = c.onSaveChosen()
            r.rec.failSave = false
            if inMenu && !sFail {
                let f = r.rec.facts
                if !saved || !r.rec.saved || f?.home != h || f?.away != a {
                    return "!save: saved score \(ks(f?.home))-\(ks(f?.away)) != \(ks(h))-\(ks(a))"
                }
                m.reset()
            }
            return "save fail=\(sFail)"
        } else if k < 30 {
            let dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            c.onDiscardConfirmed()
            r.rec.failDiscard = false
            if m.state == .saveMenu && !dFail { m.reset() }
            return "discard fail=\(dFail)"
        } else if k < 33 {
            let lk = rng.bool()
            c.setLocked(lk)
            m.setLocked(lk)
            return "setLocked \(lk)"
        } else if k < 35 {
            let son = rng.bool()
            let calls = r.rec.calls.count
            let n = r.rec.updateFactsCount
            c.applyScoreEnabled(.bool(son))
            m.settingOn = son
            if r.rec.calls.count != calls || r.rec.updateFactsCount != n { return "!scoreToggle \(son): touched the recorder" }
            return "scoreToggle \(son)"
        } else if k < 36 {
            let np = rng.intIn(1, 4)
            let min = m.state == .halftime ? m.period + 1 : (m.inPeriod() ? m.period : 1)
            if np >= min && c.applyNumPeriods(sInt(np)) { m.numPeriods = np }
            return "numPeriods \(np)"
        }
        let ms = rng.intIn(0, 10 * 60000)
        r.time.advance(Int64(ms))
        c.tick()
        return "advance \(ms)"
    }

    private func compare(_ r: ControllerRig, _ m: Model) -> String? {
        let c = r.ctl
        if c.getState() != m.state || c.getPeriod() != m.period || c.isLocked() != m.lockedOn {
            return "state/period/lock \(c.getState())/\(c.getPeriod())/\(c.isLocked()) != model \(m.state)/\(m.period)/\(m.lockedOn)"
        }
        let h = m.home()
        let a = m.away()
        if c.scoreEnabled() != (m.history != nil) { return "scoreEnabled \(c.scoreEnabled()) != model \(m.history != nil)" }
        if c.homeScore() != h || c.awayScore() != a {
            return "score \(ks(c.homeScore()))-\(ks(c.awayScore())) != model \(ks(h))-\(ks(a))"
        }
        let sc = c.score()
        if (sc == nil) != (m.history == nil) || (sc != nil && (sc?.home() != h || sc?.away() != a)) {
            return "score() tracker disagrees with model"
        }
        if m.inSession() {
            guard let f = r.rec.createdSpec, f.scoreFields == m.scoreOnAtStart else {
                return "created score fields != score on at start (\(m.scoreOnAtStart))"
            }
            let facts = r.rec.facts
            if facts?.home != h || facts?.away != a {
                return "session fields \(ks(facts?.home))-\(ks(facts?.away)) != \(ks(h))-\(ks(a))"
            }
        }
        if r.alr.goalTickCount != m.ticks { return "goalTicks \(r.alr.goalTickCount) != accepted goals \(m.ticks)" }
        return nil
    }

    private func prefill(_ r: ControllerRig, _ m: Model, _ h: Int, _ a: Int) -> String? {
        r.ctl.applyScoreEnabled(.bool(true))
        m.settingOn = true
        r.ctl.onButton()
        m.button()
        for i in 0..<(h + a) {
            if let e = doGoal(r, m, i < h) { return e }
        }
        return nil
    }

    private func run(_ base: Int, _ from: Int, _ count: Int, _ steps: Int, _ nearCap: Bool) throws {
        var accepted = 0
        var undone = 0
        var offMatches = 0
        var capHits = 0
        for it in from..<(from + count) {
            let seed = base + it
            let rng = Prng(seed)
            let on = rng.bool()
            let r = ControllerRig(on, Int64(rng.intIn(0, 1_000_000)))
            let m = Model(on)
            let np = rng.intIn(1, 4)
            if r.ctl.applyNumPeriods(sInt(np)) { m.numPeriods = np }
            if nearCap, let e = prefill(r, m, rng.intIn(250, 255), rng.intIn(250, 255)) {
                throw PropertyFailure("Property 16 failed: seed \(seed), step 0 (prefill): \(e)")
            }
            for s in 1...steps {
                let ticksBefore = m.ticks
                let sizeBefore = m.history?.count ?? -1
                let hadHistory = m.history != nil
                let startedOff = m.state == .preMatch
                let op = step(rng, r, m, nearCap)
                if op.hasPrefix("!") {
                    throw PropertyFailure("Property 16 failed: seed \(seed), step \(s) (\(op.dropFirst())): step check")
                }
                if let e = compare(r, m) { throw PropertyFailure("Property 16 failed: seed \(seed), step \(s) (\(op)): \(e)") }
                accepted += m.ticks - ticksBefore
                if op == "undo" && hadHistory, let hist = m.history, hist.count < sizeBefore { undone += 1 }
                if startedOff && m.inSession() && m.history == nil { offMatches += 1 }
            }
            capHits += m.capTaps
        }
        if accepted == 0 || undone == 0 || (!nearCap && offMatches == 0) || (nearCap && capHits == 0) {
            throw PropertyFailure(
                "Property 16: vacuous run for seeds \(base + from)...\(base + from + count - 1): goals \(accepted), " +
                    "undos \(undone), score-off matches \(offMatches), cap hits \(capHits)"
            )
        }
    }

    func testScoreUndoSeeds0() throws { try run(Self.seed, 0, Self.iterationsPerTest, Self.steps, false) }

    func testScoreUndoSeeds1() throws { try run(Self.seed, Self.iterationsPerTest, Self.iterationsPerTest, Self.steps, false) }

    func testScoreUndoSeeds2() throws { try run(Self.seed, 2 * Self.iterationsPerTest, Self.iterationsPerTest, Self.steps, false) }

    func testScoreUndoNearCap() throws { try run(Self.capSeed, 0, Self.capIterations, Self.capSteps, true) }
}
