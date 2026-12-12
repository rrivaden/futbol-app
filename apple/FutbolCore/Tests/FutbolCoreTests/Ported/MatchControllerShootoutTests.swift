// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerShootoutTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerShootoutTest.mc: the Shootout intents (extra-time-and-
// penalties task 5.5; Req 5.4, 5.5, 5.6, 5.7, 5.10, 6.1, 6.3, 6.5, 7.8, 8.5, 10.3).
// Re-expressed: `rec.etLen/penHome/penAway` read `rec.facts`; `closedLaps` is `factsAtLapClose`.
// A Garmin "setKnockoutFields" write is a fact update here (`updateFactsCount`): a Kick, an
// undo and the 31st Kick change no state, so their only possible fact update is the knockout
// push. The locked-Kick "no port call" check covers lifecycle calls and fact updates (Garmin's
// call log held both). "setKnockoutFields count == 0" with Knockout off at kickoff becomes
// "knockout facts nil".
final class MatchControllerShootoutTests: XCTestCase {
    private lazy var rig = { [self] (knockout: Bool) in ControllerRig().also {
        $0.ctl.applyHalfLength(6) // ET Length is 1...Half Length
        $0.ctl.applyEtLength(5)
        $0.ctl.applyKnockout(knockout)
    } }

    /** Button (kickoff or next Period), play [ms], End half. */


    /** Two regulation halves, then Penalties: SHOOTOUT. */






        func testKicksDecidedAndUndo() {
        var r = rig(true)
        var c = r.ctl
        r.toShootout()
        var a = r.alr
        var base = c.decidedCount()
        c.onKick(true, true)
        r.ko(0, 1, 0)
        c.onKick(false, false)
        c.onKick(true, true)
        c.onKick(false, false)
        c.onKick(true, true)
        assertEquals(0, a.shootoutDecidedCount, "decided after 5 Kicks")
        c.onKick(false, false) // 3-0 after 3 each: decided
        assertEquals(6, a.goalTickCount, "goalTick")
        assertTrue(a.shootoutDecidedCount == 1 && c.decidedCount() == base + 1, "decided count \(ks(a.shootoutDecidedCount))")
        r.ko(0, 3, 0)
        c.onKick(true, false) // still decided: no second alert
        assertEquals(1, a.shootoutDecidedCount, "alert while decided")
        assertTrue(c.onUndoKick() && c.onUndoKick(), "undo failed")
        assertEquals(1, a.shootoutDecidedCount, "alert on undo out")
        r.ko(0, 3, 0)
        c.onKick(false, false) // back into decided
        assertTrue(a.shootoutDecidedCount == 2 && c.decidedCount() == base + 2, "second decided \(ks(a.shootoutDecidedCount))")
        assertEquals(8, a.goalTickCount, "goalTick on undo")
        assertEquals(Id.shootout, c.getState(), "state changed")
        // The Session timer runs in the Shootout; GPS stays off.
        assertTrue(!r.gps.enabled && r.rec.started, "GPS on or timer off")
    }

        func testUndoEmptyAndKickCap() {
        var r = rig(true)
        var c = r.ctl
        r.toShootout()
        var writes = r.rec.updateFactsCount
        assertTrue(!c.onUndoKick(), "undo on empty Shootout")
        assertEquals(writes, r.rec.updateFactsCount, "write on empty undo")
        for i in 0..<30 { c.onKick(true, false) }
        writes = r.rec.updateFactsCount
        c.onKick(true, true)
        assertEquals(30, r.kicks(true), "home kicks")
        assertEquals(30, r.alr.goalTickCount, "goalTick")
        assertEquals(writes, r.rec.updateFactsCount, "write on 31st Kick")
        c.onKick(false, true) // the other team is not capped
        assertEquals(1, r.kicks(false), "away kick ignored")
    }

        func testLockedKicksIgnored() {
        var r = rig(true)
        var c = r.ctl
        r.toShootout()
        c.setLocked(true)
        assertTrue(c.isLocked(), "lock SHOOTOUT.contains(rejected)")
        var calls = r.rec.calls.count
        var facts = r.rec.updateFactsCount
        c.onKick(true, true)
        assertTrue(r.kicks(true) == 0 && r.alr.goalTickCount == 0, "locked Kick")
        assertTrue(r.rec.calls.count == calls && r.rec.updateFactsCount == facts, "port call while locked")
        c.setLocked(false)
        c.onKick(true, true)
        assertEquals(1, r.kicks(true), "unlocked Kick ignored")
    }

        func testEndShootoutSummaryResume() {
        var r = rig(true)
        var c = r.ctl
        r.toShootout()
        c.onKick(true, true)
        c.onKick(false, false)
        c.setLocked(true)
        c.onEndShootoutConfirmed()
        assertTrue(c.getState() == Id.summary && c.endReason() == MatchState.EndReason.endedAtShootout,
            "not Summary(ENDED_AT_SHOOTOUT)")
        assertTrue(!c.isLocked(), "still locked")
        r.ko(0, 1, 0)
        var frozen = c.summaryElapsedMs()
        r.time.advance(60000)
        c.tick()
        assertEquals(frozen, c.summaryElapsedMs(), "Elapsed not frozen")
        c.onSummaryDone()
        r.time.advance(5000)
        c.tick()
        assertEquals(frozen, c.summaryElapsedMs(), "Elapsed not Save.contains(frozen) menu")
        var calls = r.rec.calls.count
        var gpsCalls = r.gps.enableCalls + r.gps.disableCalls
        c.onResumeChosen()
        assertTrue(c.getState() == Id.shootout && c.endReason() == nil, "Resume not SHOOTOUT")
        assertTrue(r.kicks(true) == 1 && r.kicks(false) == 1, "Kicks lost")
        // Resume restarts the Session timer: exactly one start, no GPS call.
        assertTrue(r.rec.calls.count == calls + 1 && r.rec.calls[calls] == "start" &&
            r.gps.enableCalls + r.gps.disableCalls == gpsCalls, "port call on Resume: \(ks(r.rec.calls.drop(calls)))")
        c.onKick(true, true)
        c.onEndShootoutConfirmed()
        c.onSummaryDone()
        assertTrue(c.onSaveChosen(), "save failed")
        r.ko(0, 2, 0)
        assertEquals(2, r.rec.factsAtLapClose.count, "laps")
    }

        func testZeroZeroShootoutAfterEt() {
        var r = rig(true)
        var c = r.ctl
        r.playPeriod(60000)
        r.playPeriod(60000)
        c.onExtraTimeChosen()
        r.playPeriod(300000)
        r.playPeriod(300000)
        c.onPenaltiesChosen()
        assertEquals(Id.shootout, c.getState(), "no Shootout after ET2")
        c.onEndShootoutConfirmed()
        r.ko(5, 0, 0)
        c.onSummaryDone()
        assertTrue(c.onSaveChosen(), "save failed")
        r.ko(5, 0, 0)
        assertEquals(4, r.rec.factsAtLapClose.count, "laps")
    }

        func testKnockoutOffAtKickoffNoPenFields() {
        var r = rig(false)
        var c = r.ctl
        r.playPeriod(60000)
        c.applyKnockout(true)
        r.playPeriod(60000)
        c.onPenaltiesChosen()
        c.onKick(true, true)
        c.onUndoKick()
        c.onKick(false, true)
        c.onEndShootoutConfirmed()
        c.onSummaryDone()
        assertTrue(c.onSaveChosen(), "save failed")
        assertNull(r.rec.facts?.etLen, "knockout facts written")
        assertNull(r.rec.facts?.penHome, "knockout facts written")
        assertNull(r.rec.facts?.penAway, "knockout facts written")
        assertEquals(2, r.alr.goalTickCount, "goalTick")
    }
}

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func playPeriod(_ ms: Int64) {
        ctl.onButton()
        time.advance(ms)
        ctl.onEndHalfConfirmed()
        time.advance(30000)
    }
}
extension ControllerRig {
    fileprivate func toShootout() {
        playPeriod(60000)
        playPeriod(60000)
        ctl.onPenaltiesChosen()
    }
}
extension ControllerRig {
    fileprivate func kicks(_ home: Bool) -> Int { return ctl.shootout()?.kicks(home) ?? -1 }
}
extension ControllerRig {
    fileprivate func ko(_ et: Int, _ ph: Int, _ pa: Int) { assertEquals((et, ph, pa), (rec.facts?.etLen, rec.facts?.penHome, rec.facts?.penAway), "knockout facts") }
}
