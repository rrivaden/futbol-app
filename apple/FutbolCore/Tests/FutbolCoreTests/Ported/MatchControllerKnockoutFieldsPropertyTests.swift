// Port of the Garmin test, written by hand from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerKnockoutFieldsPropertyTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id

// Port of garmin/test/MatchControllerKnockoutFieldsPropertyTest.mc.
// Feature: extra-time-and-penalties, Property 12: Knockout fields follow Knockout At Kickoff
//
// Random Knockout and score settings at kickoff, later toggles, ET Length changes, Extra time or
// not, a Shootout or not, 0...2 Resume round trips, Save or app exit. After every step:
// createdSpec.knockoutFields equals Knockout At Kickoff; with Knockout off at kickoff the
// knockout facts stay nil; with it on, the facts equal
// (Extra time ? ET Length : 0, Shootout ? home : 255, Shootout ? away : 255).
// **Validates: Requirements 8.2-8.6, 10.3, 11.2 (extra-time-and-penalties)**
//
// Re-expressed: the Garmin reference reads `count("setKnockoutFields")` to know whether a
// knockout push followed Penalties (the pens stay 255 until then). The fake has no per-kind
// count, so the test tracks that push itself from the intents that make it (an accepted Kick or
// Undo kick, End shootout, an accepted ET Length). "setKnockoutFields never called" is
// "knockout facts nil"; "n == 0" with Knockout on is "knockout facts nil".
final class MatchControllerKnockoutFieldsPropertyTests: XCTestCase {
    private static let seedBase = 61000
    private static let maxSteps = 80

    private final class KfRun {
        let seed: Int
        let rng: Prng
        let r = ControllerRig()
        var ctl: MatchController { r.ctl }
        var step = 0
        var ko: Bool
        var scoreOn: Bool
        var etLen: Int
        let halfLen: Int
        var koAtKick = false
        var kicked = false
        var sawEt = false
        var sawShootout = false
        var penPushed = false // a knockout push happened since Penalties
        var resumes = 0
        let wantResumes: Int
        var endedVia = -1 // 0 Save, 1 app exit

        init(_ seed: Int) {
            self.seed = seed
            rng = Prng(seed)
            halfLen = rng.intIn(1, 45)
            etLen = rng.intIn(1, halfLen)
            scoreOn = rng.bool()
            ko = rng.next() % 4 != 0
            wantResumes = rng.next() % 3
            // Same order of Prng draws and settings calls as the source: halfLen, etLen,
            // scoreOn, ko, wantResumes; the draws do not depend on the calls.
            ctl.applyHalfLength(sInt(halfLen))
            ctl.applyEtLength(sInt(etLen))
            ctl.applyScoreEnabled(.bool(scoreOn))
            ctl.applyKnockout(.bool(ko))
        }

        func failure(_ msg: String) -> PropertyFailure {
            PropertyFailure("seed \(seed) step \(step) state \(ctl.getState()) period \(ctl.getPeriod()) koAtKick \(koAtKick): \(msg)")
        }

        func ref(_ atEnd: Bool) -> [Int]? {
            var sh = ctl.shootout()
            if sawShootout && sh == nil { return nil }
            if !atEnd && sh != nil && !penPushed { sh = nil }
            return [sawEt ? etLen : 0, sh?.score(true) ?? 255, sh?.score(false) ?? 255]
        }

        func checkAgainst(_ ref: [Int]?, _ what: String) throws {
            let f = r.rec.facts
            if !kicked {
                if f?.etLen != nil { throw failure("\(what): knockout facts before kickoff") }
                return
            }
            if r.rec.createdSpec?.knockoutFields != koAtKick { throw failure("\(what): createdSpec.knockoutFields") }
            if !koAtKick {
                if f?.etLen != nil || f?.penHome != nil || f?.penAway != nil {
                    throw failure("\(what): knockout facts with Knockout off")
                }
                return
            }
            guard let ref else { throw failure("\(what): Shootout lost") }
            let got: [Int?] = [f?.etLen, f?.penHome, f?.penAway]
            if got != ref.map({ Optional($0) }) { throw failure("\(what): facts \(got) want \(ref)") }
        }

        func check(_ what: String) throws { try checkAgainst(ref(false), what) }

        func sideStep() throws {
            step += 1
            let a = rng.next() % 8
            if a <= 2 {
                r.time.advance(Int64(1000 * (rng.next() % 900)))
                ctl.tick()
            } else if a <= 4 {
                let v = rng.intIn(1, halfLen)
                if ctl.applyEtLength(sInt(v)) {
                    etLen = v
                    if ctl.shootout() != nil { penPushed = true }
                }
            } else if a == 5 {
                ko = !ko
                ctl.applyKnockout(.bool(ko))
            } else if a == 6 {
                scoreOn = !scoreOn
                ctl.applyScoreEnabled(.bool(scoreOn))
            } else {
                ctl.onGoal(rng.bool())
            }
            try check("side")
        }

        func sideSteps(_ max: Int) throws {
            let steps = rng.next() % max
            for _ in 0..<steps { try sideStep() }
        }

        func finish(_ save: Bool) throws {
            step += 1
            let ref = ref(true)
            if save {
                if !ctl.onSaveChosen() { throw failure("save failed") }
            } else {
                ctl.onAppExit()
            }
            endedVia = save ? 0 : 1
            if !r.rec.saved || ctl.getState() != .preMatch { throw failure("not saved") }
            try checkAgainst(ref, save ? "save" : "exit")
        }

        func inPeriod() throws {
            let steps = rng.next() % 5
            for _ in 0..<steps {
                if rng.next() % 4 == 0 {
                    step += 1
                    ctl.onButton()
                    try check("pause")
                } else {
                    try sideStep()
                }
            }
            step += 1
            if rng.next() % 12 == 0 {
                try finish(false)
                return
            }
            if rng.next() % 10 == 0 {
                if ctl.getState() == .playing { ctl.onButton() }
                ctl.onStopTapped()
                try check("stop")
                return
            }
            ctl.onEndHalfConfirmed()
            try check("end half")
        }

        func fullTime() throws {
            try sideSteps(3)
            step += 1
            let c = rng.next() % 6
            if c == 0 {
                try finish(false)
                return
            }
            if ctl.offersExtraTime() && c <= 2 {
                ctl.onExtraTimeChosen()
                if ctl.getState() != .halftime { throw failure("Extra time") }
                sawEt = true
                try check("extra time")
                return
            }
            if c <= 4 {
                let nCalls = r.rec.calls.count
                let nFacts = r.rec.updateFactsCount
                penPushed = false
                ctl.onPenaltiesChosen()
                if ctl.getState() != .shootout { throw failure("Penalties") }
                // Entering the Shootout makes no lifecycle call and no knockout push; the
                // state change refreshes the live facts only.
                if r.rec.calls.count != nCalls { throw failure("Penalties made a recorder call") }
                if r.rec.updateFactsCount > nFacts + 1 { throw failure("Penalties pushed facts more than once") }
                sawShootout = true
                try check("penalties")
                return
            }
            ctl.onEndMatchConfirmed()
            try check("end match")
        }

        func shootout() throws {
            let kicks = rng.next() % 12
            for _ in 0..<kicks {
                if rng.next() % 4 == 0 { try sideStep() }
                step += 1
                guard let sh = ctl.shootout() else { throw failure("no Shootout") }
                if rng.next() % 5 == 0 {
                    if ctl.onUndoKick() { penPushed = true }
                } else {
                    let n = sh.size()
                    ctl.onKick(rng.bool(), rng.bool())
                    if sh.size() != n { penPushed = true }
                }
                try check("kick")
            }
            if rng.next() % 5 == 0 {
                try finish(false)
                return
            }
            step += 1
            ctl.onEndShootoutConfirmed()
            penPushed = true
            try check("end shootout")
        }

        func summary() throws {
            step += 1
            ctl.onSummaryDone()
            if ctl.getState() != .saveMenu { throw failure("SAVE_MENU") }
            try sideSteps(3)
            if resumes < wantResumes {
                resumes += 1
                step += 1
                ctl.onResumeChosen()
                try check("resume")
                return
            }
            try finish(true)
        }

        func run() throws {
            for _ in 0..<MatchControllerKnockoutFieldsPropertyTests.maxSteps {
                step += 1
                switch ctl.getState() {
                case .preMatch:
                    if endedVia >= 0 { return }
                    try sideSteps(3)
                    koAtKick = ko
                    kicked = true
                    step += 1
                    ctl.onButton()
                    if ctl.getState() != .playing { throw failure("kickoff") }
                    try check("kickoff")
                    try inPeriod()
                case .halftime:
                    try sideSteps(3)
                    step += 1
                    if rng.next() % 8 == 0 {
                        ctl.onEndMatchConfirmed()
                        try check("end at halftime")
                    } else {
                        ctl.onButton()
                        if ctl.getState() != .playing { throw failure("kickoff") }
                        try check("kickoff")
                        try inPeriod()
                    }
                case .playing, .paused: try inPeriod()
                case .fullTime: try fullTime()
                case .shootout: try shootout()
                case .summary: try summary()
                default: throw failure("unexpected state")
                }
            }
            throw failure("loop ended without Save or exit")
        }
    }

    private func runRange(_ from: Int, _ to: Int) throws {
        var cov = [Bool](repeating: false, count: 5)
        for i in from..<to {
            let r = KfRun(Self.seedBase + i)
            try r.run()
            cov[0] = cov[0] || !r.koAtKick
            cov[1] = cov[1] || (r.koAtKick && r.sawShootout)
            cov[2] = cov[2] || (r.koAtKick && r.sawEt)
            if r.endedVia >= 0 { cov[3 + r.endedVia] = true }
        }
        XCTAssertTrue(cov.allSatisfy { $0 }, "seeds \(from)..<\(to) coverage gap \(cov)")
    }

    func testKnockoutFields() throws {
        try runRange(0, 50)
        try runRange(50, 100)
    }

    private func playHalf(_ r: ControllerRig) {
        r.ctl.onButton()
        r.time.advance(10 * 60000)
        r.ctl.tick()
        r.ctl.onEndHalfConfirmed()
        r.time.advance(2 * 60000)
        r.ctl.tick()
    }

    private func koFacts(_ r: ControllerRig) -> [Int?] { [r.rec.facts?.etLen, r.rec.facts?.penHome, r.rec.facts?.penAway] }

    func testKnockoutFieldsExamples() {
        // (0, 255, 255)
        var r = ControllerRig()
        r.ctl.applyHalfLength(sInt(10))
        r.ctl.applyKnockout(.bool(true))
        playHalf(r)
        playHalf(r)
        XCTAssertEqual(Id.fullTime, r.ctl.getState(), "ex1: no FULL_TIME")
        r.ctl.onEndMatchConfirmed()
        r.ctl.onSummaryDone()
        XCTAssertTrue(r.ctl.onSaveChosen())
        XCTAssertEqual([0, 255, 255], koFacts(r), "ex1")
        // (et, 0, 0)
        r = ControllerRig()
        r.ctl.applyHalfLength(sInt(10))
        r.ctl.applyEtLength(sInt(8))
        r.ctl.applyKnockout(.bool(true))
        playHalf(r)
        playHalf(r)
        r.ctl.onExtraTimeChosen()
        playHalf(r)
        playHalf(r)
        XCTAssertEqual(Id.fullTime, r.ctl.getState(), "ex2: no FULL_TIME after ET")
        r.ctl.onPenaltiesChosen()
        r.ctl.onKick(true, false)
        r.ctl.onKick(false, false)
        r.ctl.onEndShootoutConfirmed()
        r.ctl.onSummaryDone()
        XCTAssertTrue(r.ctl.onSaveChosen())
        XCTAssertEqual([8, 0, 0], koFacts(r), "ex2")
        // Knockout on after kickoff: no knockout facts, even through a Shootout.
        r = ControllerRig()
        r.ctl.applyHalfLength(sInt(10))
        r.ctl.applyKnockout(.bool(false))
        r.ctl.onButton()
        r.ctl.applyKnockout(.bool(true))
        r.time.advance(10 * 60000)
        r.ctl.tick()
        r.ctl.onEndHalfConfirmed()
        playHalf(r)
        if r.ctl.getState() == .fullTime {
            r.ctl.onPenaltiesChosen()
            r.ctl.onKick(true, true)
            r.ctl.onEndShootoutConfirmed()
        } else if r.ctl.getState() == .paused || r.ctl.getState() == .playing {
            XCTFail("ex3: still playing")
            return
        }
        r.ctl.onSummaryDone()
        XCTAssertTrue(r.ctl.onSaveChosen())
        XCTAssertEqual(false, r.rec.createdSpec?.knockoutFields)
        XCTAssertEqual([nil, nil, nil], koFacts(r), "ex3")
    }
}
