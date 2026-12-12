// Feature: multi-platform-watch-apps, Property 7: Overlay events once
// For random intent sequences, OverlayEvents.poll gives exactly one end-of-half banner per
// end-of-half alert whose half is still due, and exactly one decided banner per change of the
// Shootout to decided (Garmin Toast.halfTimeIfDue / decidedIfDue). The sequences also include
// onRecorderLost; a separate check (not part of the Property 7 text) asserts exactly one
// recorder-lost toast per lostCount change.
// **Validates: Requirements 6.6**
import XCTest
@testable import FutbolCore

final class OverlayEventsPropertyTests: XCTestCase {
    private let iterations = 120
    private let seedBase = 77_000
    private let steps = 60

    private func runSeed(_ seed: Int) -> String? {
        let rng = Prng(seed)
        let r = ControllerRig()
        let ov = OverlayEvents()
        RandomMatch.kickoff(r, rng)
        for s in 0..<steps {
            let c = r.ctl
            let a0 = c.alertCount(), d0 = c.decidedCount(), l0 = c.lostCount()
            let op = RandomMatch.step(r, rng, lost: true)
            if c.getState() == .preMatch && rng.bool() { RandomMatch.kickoff(r, rng) }
            let ev = ov.poll(c)
            let half = ev.filter { if case .endOfHalfBanner = $0 { return true }; return false }
            let dec = ev.filter { if case .decidedBanner = $0 { return true }; return false }
            let lost = ev.filter { if case .recorderLostToast = $0 { return true }; return false }
            let place = "step=\(s) op=\(op)"
            let dueNow = c.clockMs() >= c.periodLengthMs()
            let wantHalf = c.alertCount() != a0 && dueNow ? 1 : 0
            if half.count != wantHalf { return "\(place): \(half.count) end-of-half banners, expected \(wantHalf)" }
            let wantDec = c.decidedCount() != d0 && (c.shootout()?.isDecided() ?? false) ? 1 : 0
            if dec.count != wantDec { return "\(place): \(dec.count) decided banners, expected \(wantDec)" }
            if lost.count != (c.lostCount() != l0 ? 1 : 0) { return "\(place): \(lost.count) lost toasts for lostCount \(l0) -> \(c.lostCount())" }
            if case .decidedBanner(let homeWins, let id, let w, let l)? = dec.first, let sh = c.shootout() {
                if homeWins != (sh.winner() == .home) || id != (homeWins ? "HomeWinsFormat" : "AwayWinsFormat") || w != sh.score(homeWins) || l != sh.score(!homeWins) {
                    return "\(place): decided banner \(dec[0])"
                }
            }
            // Polling again gives nothing.
            if !ov.poll(c).isEmpty { return "\(place): second poll not empty" }
        }
        return nil
    }

    func testProperty7OverlayEventsOnce() {
        var runs = 0
        for i in 0..<iterations {
            if let err = runSeed(seedBase + i) { XCTFail("Property 7 failed: seed=\(seedBase + i) \(err)") }
            runs += 1
        }
        XCTAssertEqual(runs, iterations)
    }

    func testDeferredPendingKeepsEventsUnseen() {
        let r = ControllerRig()
        let ov = OverlayEvents()
        r.ctl.applyHalfLength(.int(1))
        r.ctl.onButton()
        r.run(61_000)
        XCTAssertTrue(ov.poll(r.ctl, deferredPending: true).isEmpty)
        let ev = ov.poll(r.ctl)
        XCTAssertEqual(ev, [.endOfHalfBanner(endKind: .endHalfTime, textId: "HalfTimeBanner", periodLengthMs: 60000)])
        XCTAssertEqual(OverlayEvents.text(ev[0]), "HALF TIME")
        XCTAssertEqual(OverlayEvents.subText(ev[0]), "01:00")
    }
}
