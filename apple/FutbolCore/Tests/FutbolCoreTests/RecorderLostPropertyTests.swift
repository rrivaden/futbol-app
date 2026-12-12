// Feature: multi-platform-watch-apps, Property 6: Recorder lost ends the Match safely
// From random reachable states, onRecorderLost() gives Summary (or keeps Summary / Save menu)
// with end reason LOST, Elapsed frozen at the last metrics read, no recorder stop() and no GPS
// call; the Core rejects RESUME while LOST, Save and Discard still run, and the Save menu offers
// no enabled Resume item (present-menus-01 keeps a disabled one; design question 4).
// **Validates: Requirements 4.9**
import XCTest
@testable import FutbolCore

final class RecorderLostPropertyTests: XCTestCase {
    private let iterations = 150
    private let seedBase = 76_000

    private func runSeed(_ seed: Int) -> String? {
        let rng = Prng(seed)
        let r = ControllerRig()
        RandomMatch.kickoff(r, rng)
        for _ in 0..<rng.intIn(0, 40) {
            RandomMatch.step(r, rng)
            if r.ctl.getState() == .preMatch { RandomMatch.kickoff(r, rng) }
        }
        let c = r.ctl
        let before = c.getState()
        if before == .preMatch { return nil }
        let stops = r.rec.count("stop")
        let gpsCalls = r.gps.enableCalls + r.gps.disableCalls
        let lastElapsed = c.lastMetrics().elapsedTimeMs
        let frozenBefore = c.summaryElapsedMs()
        let lost0 = c.lostCount()
        let wasLost = c.endReason() == .lost
        c.onRecorderLost()
        if c.endReason() != .lost { return "\(before.garminName): end reason \(ks(c.endReason()))" }
        if before == .summary || before == .saveMenu {
            if c.getState() != before { return "\(before.garminName): state changed to \(c.getState().garminName)" }
            if c.summaryElapsedMs() != frozenBefore { return "\(before.garminName): frozen Elapsed changed" }
        } else {
            if c.getState() != .summary { return "\(before.garminName): state \(c.getState().garminName), expected SUMMARY" }
            if c.summaryElapsedMs() != lastElapsed { return "\(before.garminName): Elapsed \(ks(c.summaryElapsedMs())) != \(ks(lastElapsed))" }
        }
        if c.lostCount() != lost0 + (wasLost ? 0 : 1) { return "lostCount \(c.lostCount()) after \(lost0)" }
        if r.rec.count("stop") != stops { return "recorder stop() after lost" }
        if r.gps.enableCalls + r.gps.disableCalls != gpsCalls { return "GPS call after lost" }
        // A second call changes nothing.
        c.onRecorderLost()
        if c.lostCount() != lost0 + (wasLost ? 0 : 1) { return "second lost counted" }
        r.time.advance(5000)
        c.tick()
        if c.getState() == .summary { c.onSummaryDone() }
        if c.getState() != .saveMenu { return "not in the Save menu" }
        if MatchState.allows(.saveMenu, .resume, endReason: c.endReason()) { return "Core allows RESUME while LOST" }
        if MenuModel.saveMenu(c).items.contains(where: { $0.id == .resume && $0.enabled }) { return "Save menu offers an enabled Resume" }
        c.onResumeChosen()
        if c.getState() != .saveMenu { return "Resume acted while LOST" }
        if rng.bool() {
            if !c.onSaveChosen() || c.getState() != .preMatch { return "Save did not run while LOST" }
        } else {
            if !c.onDiscardConfirmed() || c.getState() != .preMatch { return "Discard did not run while LOST" }
        }
        return nil
    }

    func testProperty6RecorderLost() {
        var runs = 0
        for i in 0..<iterations {
            if let err = runSeed(seedBase + i) { XCTFail("Property 6 failed: seed=\(seedBase + i): \(err)") }
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
    }
}
