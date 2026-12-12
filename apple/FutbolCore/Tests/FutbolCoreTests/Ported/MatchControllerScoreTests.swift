// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/MatchControllerScoreTest.kt).
import Foundation
import XCTest
@testable import FutbolCore

private typealias Id = MatchState.Id


// Port of garmin/test/MatchControllerScoreTest.mc: goals, undo, position recording and the
// score read model (Req 11.3-11.5, 12.2-12.5, 12.7; Assumption 9).
// Re-expressed: Garmin `rec.count("setSessionFields")` is `rec.updateFactsCount`; `rec.home`,
// `rec.away`, `rec.position` are `rec.facts?.home/away/position`; `rec.lapPeriod` and
// `rec.lapStoppageSec` are the period and stoppageSec of `rec.factsAtLapClose`. The rig's
// `mark()` also counts fact updates, which Garmin counted as recorder calls.
final class MatchControllerScoreTests: XCTestCase {
    /** Session facts and the controller's scores both equal (home, away). */


        func testGoalHomeAwayPushesFields() {
        var r = ControllerRig(scoreOn: true)
        r.ctl.onButton()
        assertTrue(r.ctl.scoreEnabled() && r.fieldsMatch(0, 0), "kickoff scores not 0-0")
        assertTrue(r.rec.createdFields?.scoreFields == true, "score fields not created")
        var n = r.rec.updateFactsCount
        var u = r.updates
        r.ctl.onGoal(true)
        assertTrue(r.fieldsMatch(1, 0), "home goal not 1-0")
        assertEquals(1, r.alr.goalTickCount, "no goalTick")
        assertEquals(n + 1, r.rec.updateFactsCount, "fields not pushed")
        assertTrue(r.updates > u, "no update callback")
        r.ctl.onButton() // Paused
        // The pause itself emits a facts update in Kotlin (Garmin counted only setSessionFields).
        var n2 = r.rec.updateFactsCount
        r.ctl.onGoal(false)
        r.ctl.onGoal(false)
        assertEquals(Id.paused, r.ctl.getState(), "goal changed state")
        assertTrue(r.fieldsMatch(1, 2), "away goals not 1-2")
        assertEquals(3, r.alr.goalTickCount, "goalTick count")
        assertEquals(n2 + 2, r.rec.updateFactsCount, "fields not pushed per goal")
    }

        func testGoalNoOpWhenScoreOff() {
        var r = ControllerRig(scoreOn: false)
        r.ctl.onButton()
        assertTrue(!r.ctl.scoreEnabled() && r.ctl.score() == nil, "score enabled")
        assertTrue(r.fieldsMatch(nil, nil), "score fields not nil")
        assertTrue(r.rec.createdFields?.scoreFields == false, "score fields created")
        var m = r.mark()
        r.ctl.onGoal(true)
        r.ctl.onGoal(false)
        assertTrue(r.unchangedSince(m), "goal acted with score off")
        assertFalse(r.ctl.onUndoGoal(), "undo true with score off")

        assertTrue(r.ctl.applyScoreEnabled(true) && r.settings.scoreEnabled(), "setting not saved")
        r.ctl.onGoal(true)
        assertTrue(!r.ctl.scoreEnabled() && r.unchangedSince(m), "mid-match toggle created a score")

        // The next Match uses the new setting.
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen(), "save failed")
        r.ctl.onButton()
        assertTrue(r.ctl.scoreEnabled() && r.fieldsMatch(0, 0), "next match has no score")
    }

        func testScoreToggleOffMidMatchKeepsScore() {
        var r = ControllerRig(scoreOn: true)
        r.ctl.onButton()
        r.ctl.onGoal(true)
        var m = r.mark()
        r.ctl.applyScoreEnabled(false)
        assertTrue(r.unchangedSince(m), "toggle pushed fields")
        r.ctl.onGoal(true)
        assertTrue(r.ctl.scoreEnabled() && r.fieldsMatch(2, 0), "score lost after toggle")
        assertFalse(r.settings.scoreEnabled(), "setting not off")
    }

        func testGoalNoOpWhenLocked() {
        var r = ControllerRig(scoreOn: true)
        r.ctl.onButton()
        r.ctl.setLocked(true)
        var m = r.mark()
        r.ctl.onGoal(true)
        r.ctl.onGoal(false)
        assertTrue(r.unchangedSince(m) && r.fieldsMatch(0, 0), "goal acted while locked")
        r.ctl.setLocked(false)
        r.ctl.onGoal(false)
        assertTrue(r.fieldsMatch(0, 1) && r.alr.goalTickCount == 1, "goal after unlock")
    }

        func testGoalNoOpOutsidePeriod() {
        var r = ControllerRig(scoreOn: true)
        var m = r.mark()
        r.ctl.onGoal(true)
        assertTrue(r.unchangedSince(m) && !r.ctl.onUndoGoal() && r.ctl.homeScore() == nil, "goal PreMatch.contains(acted)")

        r.ctl.onButton()
        r.ctl.onGoal(true) // 1-0 in Period 1
        r.time.advance(60000)
        r.ctl.onEndHalfConfirmed()
        assertEquals(Id.halftime, r.ctl.getState(), "not Halftime")
        m = r.mark()
        r.ctl.onGoal(false)
        assertFalse(r.ctl.onUndoGoal(), "Halftime.contains(undo)")
        assertTrue(r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal Halftime.contains(acted)")

        r.ctl.onButton()
        r.ctl.onEndHalfConfirmed() // last Period -> Summary
        assertEquals(Id.summary, r.ctl.getState(), "not Summary")
        m = r.mark()
        r.ctl.onGoal(false)
        assertFalse(r.ctl.onUndoGoal(), "Summary.contains(undo)")
        assertTrue(r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal Summary.contains(acted)")

        r.ctl.onSummaryDone()
        assertEquals(Id.saveMenu, r.ctl.getState(), "not SaveMenu")
        // Leaving Summary emits a facts update in Kotlin; Garmin's mark counted no field call there.
        assertTrue(r.rec.calls.count == m[0] && r.alr.goalTickCount == m[2], "leaving Summary acted")
        m = r.mark()
        r.ctl.onGoal(true)
        assertFalse(r.ctl.onUndoGoal(), "SaveMenu.contains(undo)")
        assertTrue(r.unchangedSince(m) && r.fieldsMatch(1, 0), "goal SaveMenu.contains(acted)")

        // Final scores reach the saved activity (Req 12.5).
        assertTrue(r.ctl.onSaveChosen() && r.rec.saved && r.rec.facts?.home == 1 && r.rec.facts?.away == 0,
            "final score not saved")
    }

        func testUndoGoal() {
        var r = ControllerRig(scoreOn: true)
        r.ctl.onButton()
        var m = r.mark()
        assertFalse(r.ctl.onUndoGoal(), "undo true with no goals")
        assertTrue(r.unchangedSince(m), "empty undo acted")

        r.ctl.onGoal(true)
        r.ctl.onGoal(false)
        r.ctl.onGoal(true) // 2-1, last goal home
        var n = r.rec.updateFactsCount
        var ticks = r.alr.goalTickCount
        assertTrue(r.ctl.onUndoGoal() && r.fieldsMatch(1, 1), "undo not 1-1")
        assertEquals(n + 1, r.rec.updateFactsCount, "undo did not push fields")
        assertEquals(ticks, r.alr.goalTickCount, "undo vibrated")
        assertTrue(r.ctl.onUndoGoal() && r.fieldsMatch(1, 0), "undo not 1-0")
        r.ctl.onButton() // Paused: undo still allowed
        assertTrue(r.ctl.onUndoGoal() && r.fieldsMatch(0, 0), "undo not 0-0")
        n = r.rec.updateFactsCount
        assertTrue(!r.ctl.onUndoGoal() && r.rec.updateFactsCount == n, "undo past empty")
    }

        func testPositionWrittenAtStartAndOnChange() {
        var r = ControllerRig(scoreOn: true)
        assertTrue(r.ctl.applyPosition(2) && r.rec.calls.isEmpty && r.rec.updateFactsCount == 0,
            "PreMatch position change touched the recorder")
        assertTrue(r.ctl.applyPosition(0), "set None failed")
        r.ctl.onButton()
        assertEquals(0, r.rec.facts?.position, "start position not 0 (None)")
        var n = r.rec.updateFactsCount
        assertTrue(r.ctl.applyPosition(3) && r.rec.facts?.position == 3, "position 3 not written")
        assertEquals(n + 1, r.rec.updateFactsCount, "position change not pushed")
        assertTrue(!r.ctl.applyPosition(5) && r.rec.facts?.position == 3 && r.rec.updateFactsCount == n + 1,
            "invalid position applied")
        r.ctl.onGoal(true)
        assertTrue(r.rec.facts?.position == 3 && r.fieldsMatch(1, 0), "goal lost position")
        r.ctl.onButton()
        r.ctl.onStopTapped()
        r.ctl.onSummaryDone()
        assertTrue(r.ctl.onSaveChosen() && r.rec.facts?.position == 3, "saved position not 3")
    }

        func testPositionAffectsNothingElse() {
        var a = ControllerRig(scoreOn: true)
        var b = ControllerRig(scoreOn: true)
        b.ctl.applyPosition(4)
        for (i, r) in [a, b].withIndex() {
            r.met.hr = 150
            r.met.distanceM = 0.0
            r.ctl.onButton()
            if i == 1 { r.ctl.applyPosition(1) }
            r.time.advance(30 * Int64(60000))
            r.met.distanceM = 3000.0
            r.ctl.tick()
            r.ctl.onButton() // pause
            if i == 1 { r.ctl.applyPosition(2) }
            r.time.advance(16 * Int64(60000))
            r.ctl.tick() // past 45:00 -> alert
            r.ctl.onEndHalfConfirmed()
        }
        assertTrue(a.ctl.getState() == b.ctl.getState() && a.ctl.getPeriod() == b.ctl.getPeriod(), "state differs")
        assertTrue(a.ctl.clockMs() == b.ctl.clockMs() && a.ctl.stoppageMs() == b.ctl.stoppageMs(), "clock differs")
        assertTrue(a.alr.endOfHalfCount == b.alr.endOfHalfCount && a.alr.endOfHalfCount == 1, "alerts differ")
        var pa = a.ctl.periodStats()
        var pb = b.ctl.periodStats()
        assertTrue(pa.count == 1 && pb.count == 1, "stats count differs")
        var sa = pa[0]
        var sb = pb[0]
        assertTrue(sa.playingMs == sb.playingMs && sa.durationMs == sb.durationMs &&
            sa.distanceM == sb.distanceM && sa.avgHr == sb.avgHr &&
            sa.maxHr == sb.maxHr && sa.stoppageMs == sb.stoppageMs, "stats differ")
        assertEquals(a.ctl.totalPlayingMs(), b.ctl.totalPlayingMs(), "total differs")
        var lapsA = a.rec.factsAtLapClose.map { ($0?.period, $0?.stoppageSec) }
        var lapsB = b.rec.factsAtLapClose.map { ($0?.period, $0?.stoppageSec) }
        assertTrue(a.rec.count("addLap") == b.rec.count("addLap") && lapsA == lapsB, "laps differ")
        assertTrue(a.rec.calls == b.rec.calls && b.rec.updateFactsCount == a.rec.updateFactsCount + 2,
            "recorder calls differ beyond position pushes")
        assertTrue(a.rec.facts?.position == 0 && b.rec.facts?.position == 2, "positions wrong")
    }
}

// Kotlin extension functions.
extension ControllerRig {
    fileprivate func fieldsMatch(_ home: Int?, _ away: Int?) -> Bool { return rec.facts?.home == home && rec.facts?.away == away &&
            ctl.homeScore() == home && ctl.awayScore() == away }
}
