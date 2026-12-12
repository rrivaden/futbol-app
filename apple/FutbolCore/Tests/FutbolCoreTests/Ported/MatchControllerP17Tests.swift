// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerP17Test.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerP17Test.mc.
// Feature: futbol-activity-tracker, Property 17: Position recording
//
// For any valid position p, the session position fact written before save() equals p (0 for
// None), and no other controller output differs between twin runs A (default None) and B
// (random applyPosition(v), v in -1...5 or nil) driven by the same intents.
// Same seeds and op table as the Garmin test.
// Re-expressed: a `setSessionFields` push is one `updateFacts` call; the Garmin call log
// "without setSessionFields" is the fake's lifecycle log (which never contains updateFacts);
// `rec.position` is `rec.facts.position`; the other session and lap fields and `closedLaps`
// are compared as whole `MatchFacts` (current facts and `factsAtLapClose`) with position
// masked to 0. "Stored value" checks compare the whole store map (rejected values) and the
// position read back by a fresh SettingsModel (accepted values), so they do not depend on
// the store key.
// **Validates: Requirements 11.3, 11.4, 11.5**
final class MatchControllerP17Tests: XCTestCase {
    private static let iterationsPerTest = 25
    private static let steps = 60
    private static let seed = 170000

    private final class Model {
        var state = Id.preMatch
        var period = 0
        var numPeriods = 2
        var endedAtHt = false
        var lockedOn = false
        var position = 0
        var extraPushes = 0

        func inSession() -> Bool { state != .preMatch }

        func minNumPeriods() -> Int {
            switch state {
            case .playing, .paused, .summary, .saveMenu: return period
            case .halftime: return period + 1
            default: return 1
            }
        }

        func reset() {
            endedAtHt = false
            state = .preMatch
            period = 0
            lockedOn = false
        }

        func button(_ createFails: Bool) {
            switch state {
            case .preMatch:
                if !createFails {
                    state = .playing
                    period = 1
                    lockedOn = false
                }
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
                lockedOn = false
            }
        }

        func endHalf() {
            if state != .playing && state != .paused { return }
            if period < numPeriods {
                state = .halftime
            } else {
                state = .summary
                lockedOn = false
            }
        }

        func summaryDone() {
            if state == .summary { state = .saveMenu }
        }

        func endMatch() {
            if state == .halftime {
                state = .summary
                lockedOn = false
                endedAtHt = true
            }
        }

        func resumeChosen() {
            if state == .saveMenu && endedAtHt {
                state = .halftime
                endedAtHt = false
                if numPeriods <= period { numPeriods = period + 1 }
            } else if state == .saveMenu {
                state = .playing
            }
        }

        func finish(_ success: Bool) -> Bool {
            if state == .saveMenu && success {
                reset()
                return true
            }
            return false
        }

        func setLocked(_ on: Bool) {
            if !on {
                lockedOn = false
            } else if state == .playing || state == .paused || state == .halftime {
                lockedOn = true
            }
        }

        func numPeriodsOk(_ v: Int) -> Bool { v >= max(1, minNumPeriods()) && v <= 4 }
        func positionOk(_ v: Int?) -> Bool {
            guard let v else { return false }
            return v >= 0 && v <= 4
        }
    }

    private func masked(_ f: MatchFacts?) -> MatchFacts? {
        guard var f else { return nil }
        f.position = 0
        return f
    }

    private func eqStats(_ x: PeriodStats, _ y: PeriodStats) -> Bool {
        x.period == y.period && x.durationMs == y.durationMs && x.stoppageMs == y.stoppageMs &&
            x.playingMs == y.playingMs && x.distanceM == y.distanceM && x.avgHr == y.avgHr &&
            x.maxHr == y.maxHr && x.maxSpeedMps == y.maxSpeedMps
    }

    private func compareTwins(_ a: ControllerRig, _ b: ControllerRig) -> String? {
        let ca = a.ctl
        let cb = b.ctl
        if ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod() || ca.endReason() != cb.endReason() {
            return "state/period/endReason differ: A \(ca.getState())/\(ca.getPeriod())/\(ks(ca.endReason())) " +
                "B \(cb.getState())/\(cb.getPeriod())/\(ks(cb.endReason()))"
        }
        if ca.isLocked() != cb.isLocked() || ca.startFailed() != cb.startFailed() { return "lock/startFailed differ" }
        if ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs() {
            return "clock differs: A \(ca.clockMs()) B \(cb.clockMs())"
        }
        if ca.periodPlayingMs() != cb.periodPlayingMs() || ca.totalPlayingMs() != cb.totalPlayingMs() ||
            ca.halftimeMs() != cb.halftimeMs() || ca.minNumPeriods() != cb.minNumPeriods() {
            return "playing/halftime/minNumPeriods differ"
        }
        if ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore() || ca.scoreEnabled() != cb.scoreEnabled() {
            return "score differs"
        }
        if a.alr.endOfHalfCount != b.alr.endOfHalfCount || a.alr.goalTickCount != b.alr.goalTickCount {
            return "alerts differ: A \(a.alr.endOfHalfCount)/\(a.alr.goalTickCount) B \(b.alr.endOfHalfCount)/\(b.alr.goalTickCount)"
        }
        if a.gps.enabled != b.gps.enabled || a.gps.enableCalls != b.gps.enableCalls || a.gps.disableCalls != b.gps.disableCalls {
            return "GPS differs"
        }
        let ra = a.rec
        let rb = b.rec
        if ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved ||
            ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs() {
            return "recorder status differs"
        }
        if masked(ra.facts) != masked(rb.facts) {
            return "non-position facts differ: A \(String(describing: ra.facts)) B \(String(describing: rb.facts))"
        }
        if ra.factsAtLapClose.count != rb.factsAtLapClose.count { return "closed lap count differs" }
        for i in ra.factsAtLapClose.indices where masked(ra.factsAtLapClose[i]) != masked(rb.factsAtLapClose[i]) {
            return "closed lap \(i) differs"
        }
        let sa = ca.periodStats()
        let sb = cb.periodStats()
        if sa.count != sb.count { return "periodStats count differs" }
        for j in sa.indices where !eqStats(sa[j], sb[j]) { return "periodStats \(j) differ" }
        if ca.snapshot().timerTimeMs != cb.snapshot().timerTimeMs || ca.snapshot().distanceM != cb.snapshot().distanceM {
            return "snapshot differs"
        }
        if ra.calls != rb.calls { return "recorder call log differs: A \(ra.calls) B \(rb.calls)" }
        return nil
    }

    private func checkModel(_ b: ControllerRig, _ m: Model, _ aPushes: Int) -> String? {
        let c = b.ctl
        if c.getState() != m.state || c.getPeriod() != m.period {
            return "B state/period \(c.getState())/\(c.getPeriod()) != model \(m.state)/\(m.period)"
        }
        if m.inSession() && b.rec.facts?.position != m.position {
            return "recorder position \(ks(b.rec.facts?.position)) != \(m.position) in Session"
        }
        if b.settings.position() != m.position { return "setting \(b.settings.position()) != \(m.position)" }
        if b.rec.updateFactsCount != aPushes + m.extraPushes {
            return "B updateFacts \(b.rec.updateFactsCount) != A \(aPushes) + \(m.extraPushes)"
        }
        return nil
    }

    private func storedPosition(_ r: ControllerRig) -> Int {
        let s = SettingsModel(r.store)
        s.load()
        return s.position()
    }

    private func stepPosition(_ rng: Prng, _ b: ControllerRig, _ m: Model) -> String {
        let a = rng.intIn(-1, 6)
        let v: Int? = a == 6 ? nil : a
        let op = "position \(ks(v))"
        let callsBefore = b.rec.calls.count
        let factsBefore = b.rec.updateFactsCount
        let storeBefore = b.store.data
        let ok = b.ctl.applyPosition(v.map { sInt($0) })
        let addedCalls = b.rec.calls.count - callsBefore
        let addedFacts = b.rec.updateFactsCount - factsBefore
        guard let pos = v, m.positionOk(v) else {
            if ok { return "!\(op): invalid value accepted" }
            if addedCalls != 0 || addedFacts != 0 { return "!\(op): rejected value touched the recorder" }
            if b.store.data != storeBefore { return "!\(op): rejected value stored" }
            return "\(op) rejected"
        }
        if !ok { return "!\(op): valid value rejected" }
        m.position = pos
        if storedPosition(b) != m.position { return "!\(op): stored \(storedPosition(b))" }
        if m.inSession() {
            m.extraPushes += 1
            if addedCalls != 0 || addedFacts != 1 {
                return "!\(op): \(addedCalls) lifecycle calls / \(addedFacts) updateFacts during Session, expected 0 / 1"
            }
            if b.rec.facts?.position != m.position { return "!\(op): recorder position \(ks(b.rec.facts?.position))" }
        } else if addedCalls != 0 || addedFacts != 0 {
            return "!\(op): PreMatch change touched the recorder"
        }
        return op
    }

    private func stepBoth(_ rng: Prng, _ a: ControllerRig, _ b: ControllerRig, _ m: Model) -> String {
        let rigs = [a, b]
        let k = rng.intIn(0, 41)
        if k >= 40 {
            a.ctl.onEndMatchConfirmed()
            b.ctl.onEndMatchConfirmed()
            m.endMatch()
            return "endMatch"
        } else if k < 9 {
            let cf = m.state == .preMatch && rng.intIn(0, 4) == 0
            for r in rigs {
                r.rec.failCreate = cf
                r.ctl.onButton()
                r.rec.failCreate = false
            }
            let kickoff = m.state == .preMatch && !cf
            m.button(cf)
            if kickoff && (b.rec.facts?.position != m.position || a.rec.facts?.position != 0) {
                return "!kickoff: positions A \(ks(a.rec.facts?.position)) B \(ks(b.rec.facts?.position)), expected 0 / \(m.position)"
            }
            return "button" + (cf ? " createFail" : "")
        } else if k < 10 {
            a.ctl.onResumeTapped()
            b.ctl.onResumeTapped()
            m.resumeTap()
            return "resumeTap"
        } else if k < 11 {
            a.ctl.onStopTapped()
            b.ctl.onStopTapped()
            m.stopTap()
            return "stopTap"
        } else if k < 15 {
            a.ctl.onEndHalfConfirmed()
            b.ctl.onEndHalfConfirmed()
            m.endHalf()
            return "endHalf"
        } else if k < 16 {
            a.ctl.onSummaryDone()
            b.ctl.onSummaryDone()
            m.summaryDone()
            return "summaryDone"
        } else if k < 17 {
            a.ctl.onResumeChosen()
            b.ctl.onResumeChosen()
            m.resumeChosen()
            return "resumeChosen"
        } else if k < 19 {
            let sf = rng.intIn(0, 2) == 0
            let res = rigs.map { r -> Bool in
                r.rec.failSave = sf
                let x = r.ctl.onSaveChosen()
                r.rec.failSave = false
                return x
            }
            let ended = m.finish(!sf)
            let op = "save fail=\(sf)"
            if res[0] != res[1] || res[1] != ended { return "!\(op): results A \(res[0]) B \(res[1]), model \(ended)" }
            if ended && (b.rec.facts?.position != m.position || a.rec.facts?.position != 0 || !b.rec.saved) {
                return "!\(op): saved positions A \(ks(a.rec.facts?.position)) B \(ks(b.rec.facts?.position)), expected 0 / \(m.position)"
            }
            return op
        } else if k < 20 {
            let df = rng.intIn(0, 2) == 0
            let dres = rigs.map { r -> Bool in
                r.rec.failDiscard = df
                let x = r.ctl.onDiscardConfirmed()
                r.rec.failDiscard = false
                return x
            }
            let dEnded = m.finish(!df)
            if dres[0] != dres[1] || dres[1] != dEnded { return "!discard fail=\(df): results differ" }
            return "discard fail=\(df)"
        } else if k < 22 {
            let on = rng.bool()
            a.ctl.setLocked(on)
            b.ctl.setLocked(on)
            m.setLocked(on)
            return "setLocked \(on)"
        } else if k < 24 {
            let home = rng.bool()
            a.ctl.onGoal(home)
            b.ctl.onGoal(home)
            return "goal \(home)"
        } else if k < 25 {
            if a.ctl.onUndoGoal() != b.ctl.onUndoGoal() { return "!undo: results differ" }
            return "undo"
        } else if k < 26 {
            let np = rng.intIn(0, 5)
            let want = m.numPeriodsOk(np)
            let ra = a.ctl.applyNumPeriods(sInt(np))
            let rb = b.ctl.applyNumPeriods(sInt(np))
            if ra != rb || rb != want { return "!numPeriods \(np): results A \(ra) B \(rb), model \(want)" }
            if want { m.numPeriods = np }
            return "numPeriods \(np)"
        } else if k < 28 {
            let len = rng.intIn(0, 61)
            if a.ctl.applyHalfLength(sInt(len)) != b.ctl.applyHalfLength(sInt(len)) { return "!halfLength \(len): results differ" }
            return "halfLength \(len)"
        } else if k < 29 {
            let se = rng.bool()
            a.ctl.applyScoreEnabled(.bool(se))
            b.ctl.applyScoreEnabled(.bool(se))
            return "scoreEnabled \(se)"
        } else if k < 30 {
            let hr: Int? = rng.intIn(0, 3) == 0 ? nil : rng.intIn(60, 200)
            let dist: Double? = rng.intIn(0, 3) == 0 ? nil : Double(rng.intIn(0, 12000))
            let spd: Double? = rng.intIn(0, 3) == 0 ? nil : Double(rng.intIn(0, 90)) / 10.0
            for r in rigs {
                r.met.hr = hr
                r.met.distanceM = dist
                r.met.speedMps = spd
            }
            return "metrics hr=\(ks(hr)) d=\(ks(dist)) v=\(ks(spd))"
        } else if k < 32 {
            a.ctl.tick()
            b.ctl.tick()
            return "tick"
        } else if k < 34 {
            let over = Int64(a.settings.halfLength()) * 60000 + Int64(rng.intIn(0, 10 * 60000))
            a.time.advance(over)
            b.time.advance(over)
            a.ctl.tick()
            b.ctl.tick()
            return "overrun \(over)"
        } else if k == 34 && rng.intIn(0, 3) == 0 {
            let wasSession = m.inSession()
            a.ctl.onAppExit()
            b.ctl.onAppExit()
            if wasSession {
                m.reset()
                if b.rec.facts?.position != m.position || a.rec.facts?.position != 0 || !b.rec.saved {
                    return "!appExit: saved positions A \(ks(a.rec.facts?.position)) B \(ks(b.rec.facts?.position)), expected 0 / \(m.position)"
                }
            }
            return "appExit"
        }
        let ms = rng.intIn(0, 3) == 0 ? rng.intIn(0, 1000) : rng.intIn(0, 10 * 60000)
        let t = rng.bool()
        for r in rigs {
            r.time.advance(Int64(ms))
            if t { r.ctl.tick() }
        }
        return "advance \(ms)" + (t ? " +tick" : "")
    }

    private func run(_ from: Int, _ count: Int) throws {
        var inSessionChanges = 0
        var kickoffs = 0
        for it in from..<(from + count) {
            let seed = Self.seed + it
            let rng = Prng(seed)
            let t0 = Int64(rng.intIn(0, 1_000_000))
            let a = ControllerRig(startMs: t0)
            let b = ControllerRig(startMs: t0)
            let m = Model()
            for s in 1...Self.steps {
                let wasSession = m.inSession()
                let wasPreMatch = m.state == .preMatch
                let pushesBefore = m.extraPushes
                let op = rng.intIn(0, 5) == 0 ? stepPosition(rng, b, m) : stepBoth(rng, a, b, m)
                if op.hasPrefix("!") {
                    throw PropertyFailure("Property 17 failed: seed \(seed), step \(s) (\(op.dropFirst())): step check")
                }
                if m.extraPushes > pushesBefore && wasSession { inSessionChanges += 1 }
                if wasPreMatch && m.state != .preMatch { kickoffs += 1 }
                if let e = compareTwins(a, b) ?? checkModel(b, m, a.rec.updateFactsCount) {
                    throw PropertyFailure("Property 17 failed: seed \(seed), step \(s) (\(op)): \(e)")
                }
            }
            if storedPosition(b) != m.position {
                throw PropertyFailure(
                    "Property 17 failed: seed \(seed), step \(Self.steps) (reload): reloaded position \(storedPosition(b)) != \(m.position)"
                )
            }
        }
        if inSessionChanges == 0 || kickoffs == 0 {
            throw PropertyFailure(
                "Property 17: vacuous run in seeds \(Self.seed + from)...\(Self.seed + from + count - 1) " +
                    "(\(kickoffs) kickoffs, \(inSessionChanges) in-Session changes)"
            )
        }
    }

    func testPositionRecordingSeeds0() throws { try run(0, Self.iterationsPerTest) }

    func testPositionRecordingSeeds1() throws { try run(Self.iterationsPerTest, Self.iterationsPerTest) }

    func testPositionRecordingSeeds2() throws { try run(2 * Self.iterationsPerTest, Self.iterationsPerTest) }

    func testPositionRecordingSeeds3() throws { try run(3 * Self.iterationsPerTest, Self.iterationsPerTest) }

    func testPositionRecordingSeeds4() throws { try run(4 * Self.iterationsPerTest, Self.iterationsPerTest) }
}
