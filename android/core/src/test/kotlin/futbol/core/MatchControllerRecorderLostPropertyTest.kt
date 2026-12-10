package futbol.core

// Feature: multi-platform-watch-apps, Property 6: Recorder lost
//
// From any in-Match state, onRecorderLost() reaches Summary with LOST, freezes Elapsed, and the
// Save menu offers no Resume (edges per design "Match_Journal and recovery", `onRecorderLost()`).
// Random Match traces (random settings, random allowed intents and ticks) get onRecorderLost()
// injected at a random step; each run plays up to two Matches. Clauses checked at every loss:
//   C1 PRE_MATCH: no-op (state, end reason, lostCount, recorder, GPS, toast all unchanged).
//   C2 PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT: state SUMMARY, end reason LOST, lock off
//      (Summary entry path), Elapsed = elapsedTimeMs of the last metrics read.
//   C3 SUMMARY, SAVE_MENU (end reason not LOST): state kept, end reason LOST, frozen Elapsed kept.
//   C4 No recorder lifecycle call (no stop()) and no GPS call at the loss.
//   C5 lostCount +1 and exactly one RecorderLostToast per change to LOST; a repeat while LOST
//      changes nothing; lostCount is per loss, so after the run it equals the Matches lost.
//   C6 After the loss, until Save or Discard: end reason stays LOST, state SUMMARY or SAVE_MENU,
//      Elapsed stays frozen across ticks, Resume rejected by MatchState.allows and the
//      controller (no start(), state kept).
//   C7 Save and Discard still run: a failed attempt keeps SAVE_MENU and LOST, the next one
//      reaches PRE_MATCH with no end reason.
// The journal clause (`recorderLost` entry) belongs to task 4.9 and is not checked here.
// **Validates: Requirement 4.9**

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.present.OverlayEvents
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

class MatchControllerRecorderLostPropertyTest {
    private companion object {
        const val SEED_BASE = 72000
        const val ITERATIONS = 150
        const val MAX_STEPS = 300
        const val MIN_HITS = 10
        val IN_MATCH = listOf(
            Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.FULL_TIME, Id.SHOOTOUT, Id.SUMMARY, Id.SAVE_MENU,
        )
    }

    private class Run(val seed: Int, val hits: MutableMap<String, Int>) {
        val rng = Prng(seed)
        val r = ControllerRig()
        val ctl = r.ctl
        val overlay = OverlayEvents()
        var step = 0
        var op = "init"
        var matchesLost = 0

        fun fail(msg: String): Nothing =
            fail("seed $seed step $step op $op state ${ctl.getState()} reason ${ctl.endReason()}: $msg")

        fun hit(key: String) {
            hits[key] = (hits[key] ?: 0) + 1
        }

        /** Toasts due since the last poll; drains the other overlay events. */
        fun lostToasts(): Int = overlay.poll(ctl).count { it is OverlayEvents.RecorderLostToast }

        fun drain() {
            if (lostToasts() != 0) fail("RecorderLostToast without a loss")
        }

        fun tickFor(maxSec: Int) {
            r.time.advance(1000L * (1 + rng.next() % maxSec))
            ctl.tick()
        }

        /** One random intent valid for the current state (the Match goes on, never Save/Discard). */
        fun drive(target: Id) {
            step++
            // Bias toward a Full-Time Decision and the Shootout when they are the target, so the
            // deep states get enough losses; the rest of the walk stays random.
            val deep = target == Id.FULL_TIME || target == Id.SHOOTOUT
            if (deep && rng.next() % 2 == 0) {
                when (ctl.getState()) {
                    Id.PLAYING -> { op = "endHalf"; ctl.setLocked(false); ctl.onEndHalfConfirmed(); drain(); return }
                    Id.PAUSED -> { op = "resume"; ctl.onButton(); drain(); return }
                    Id.HALFTIME -> { op = "nextPeriod"; ctl.onButton(); drain(); return }
                    Id.FULL_TIME -> if (target == Id.SHOOTOUT) {
                        op = "penalties"; ctl.onPenaltiesChosen(); drain(); return
                    }
                    else -> {}
                }
            }
            when (ctl.getState()) {
                Id.PLAYING -> when (rng.next() % 7) {
                    0, 1 -> { op = "tick"; tickFor(600) }
                    2 -> { op = "goal"; ctl.onGoal(rng.bool()) }
                    3 -> { op = "lock"; ctl.setLocked(true) }
                    4 -> { op = "pause"; ctl.onButton() }
                    else -> { op = "endHalf"; ctl.setLocked(false); ctl.onEndHalfConfirmed() }
                }
                Id.PAUSED -> when (rng.next() % 5) {
                    0, 1 -> { op = "tick"; tickFor(120) }
                    2 -> { op = "resume"; ctl.onButton() }
                    3 -> { op = "resumeTap"; ctl.setLocked(false); ctl.onResumeTapped() }
                    else -> { op = "stopTap"; ctl.setLocked(false); ctl.onStopTapped() }
                }
                Id.HALFTIME -> when (rng.next() % 5) {
                    0, 1 -> { op = "tick"; tickFor(300) }
                    2 -> { op = "lock"; ctl.setLocked(true) }
                    3 -> { op = "nextPeriod"; ctl.onButton() }
                    else -> { op = "endMatch"; ctl.setLocked(false); ctl.onEndMatchConfirmed() }
                }
                Id.FULL_TIME -> when (rng.next() % 4) {
                    0 -> { op = "tick"; tickFor(60) }
                    1 -> { op = "extraTime"; ctl.onExtraTimeChosen() }
                    2 -> { op = "penalties"; ctl.onPenaltiesChosen() }
                    else -> { op = "endMatch"; ctl.onFullTimeEndMatch() }
                }
                Id.SHOOTOUT -> when (rng.next() % 6) {
                    0 -> { op = "tick"; tickFor(60) }
                    1, 2, 3 -> { op = "kick"; ctl.setLocked(false); ctl.onKick(rng.bool(), rng.bool()) }
                    4 -> { op = "undoKick"; ctl.onUndoKick() }
                    else -> { op = "endShootout"; ctl.onEndShootoutConfirmed() }
                }
                Id.SUMMARY -> if (rng.next() % 3 == 0) {
                    op = "tick"; tickFor(60)
                } else {
                    op = "summaryDone"; ctl.onSummaryDone()
                }
                Id.SAVE_MENU -> if (rng.next() % 3 == 0) {
                    op = "tick"; tickFor(60)
                } else {
                    op = "resumeChosen"; ctl.onResumeChosen()
                }
                Id.PRE_MATCH -> fail("Match ended without Save or Discard")
            }
            drain()
        }

        /** onRecorderLost() in the current state with clauses C1..C5. */
        fun lose() {
            op = "recorderLost"
            val s = ctl.getState()
            val r0 = ctl.endReason()
            val lostBefore = ctl.lostCount()
            val lastElapsed = ctl.lastMetrics().elapsedTimeMs
            val frozenBefore = ctl.summaryElapsedMs()
            val nCalls = r.rec.calls.size
            val en = r.gps.enableCalls
            val dis = r.gps.disableCalls
            val mark = r.mark()
            ctl.onRecorderLost()
            val toasts = lostToasts()
            val newCalls = r.rec.calls.subList(nCalls, r.rec.calls.size).toList()
            if (newCalls.isNotEmpty()) fail("C4 recorder calls $newCalls from $s")
            if (r.gps.enableCalls != en || r.gps.disableCalls != dis) fail("C4 GPS call from $s")
            when {
                s == Id.PRE_MATCH -> {
                    hit("PRE_MATCH")
                    if (ctl.getState() != Id.PRE_MATCH || ctl.endReason() != null) fail("C1 not a no-op")
                    if (ctl.lostCount() != lostBefore || toasts != 0) fail("C1 counted a loss")
                    if (!r.unchangedSince(mark)) fail("C1 recorder or alert activity")
                }
                r0 == EndReason.LOST -> {
                    hit("repeat")
                    if (ctl.getState() != s) fail("C5 repeat changed state")
                    if (ctl.summaryElapsedMs() != frozenBefore) fail("C5 repeat changed Elapsed")
                    if (ctl.lostCount() != lostBefore || toasts != 0) fail("C5 repeat counted again")
                }
                s == Id.SUMMARY || s == Id.SAVE_MENU -> {
                    hit(s.name)
                    if (ctl.getState() != s) fail("C3 state $s -> ${ctl.getState()}")
                    if (ctl.endReason() != EndReason.LOST) fail("C3 end reason")
                    if (ctl.summaryElapsedMs() != frozenBefore) {
                        fail("C3 Elapsed $frozenBefore -> ${ctl.summaryElapsedMs()}")
                    }
                    if (ctl.lostCount() != lostBefore + 1 || toasts != 1) {
                        fail("C5 lostCount $lostBefore -> ${ctl.lostCount()}, toasts $toasts")
                    }
                }
                else -> {
                    hit(s.name)
                    if (ctl.getState() != Id.SUMMARY) fail("C2 state $s -> ${ctl.getState()}")
                    if (ctl.endReason() != EndReason.LOST) fail("C2 end reason")
                    if (ctl.isLocked()) fail("C2 lock kept")
                    if (ctl.summaryElapsedMs() != lastElapsed) {
                        fail("C2 Elapsed ${ctl.summaryElapsedMs()} != last read $lastElapsed")
                    }
                    if (ctl.lostCount() != lostBefore + 1 || toasts != 1) {
                        fail("C5 lostCount $lostBefore -> ${ctl.lostCount()}, toasts $toasts")
                    }
                }
            }
        }

        fun checkLost(frozen: Long?) {
            val st = ctl.getState()
            if (st != Id.SUMMARY && st != Id.SAVE_MENU) fail("C6 left Summary/Save menu")
            if (ctl.endReason() != EndReason.LOST) fail("C6 end reason")
            if (ctl.summaryElapsedMs() != frozen) fail("C6 Elapsed $frozen -> ${ctl.summaryElapsedMs()}")
            if (MatchState.allows(Id.SAVE_MENU, MatchState.Intent.RESUME, EndReason.LOST)) fail("C6 allows RESUME")
        }

        /** After the loss: random ticks, repeats, Resume attempts (C6), then Save or Discard (C7). */
        fun afterLoss() {
            val frozen = ctl.summaryElapsedMs()
            val starts = r.rec.calls.count { it == "start" }
            repeat(rng.intIn(1, 6)) {
                step++
                when (rng.next() % 5) {
                    0 -> { op = "tick"; tickFor(300) }
                    1 -> lose()
                    2 -> { op = "summaryDone"; ctl.onSummaryDone() }
                    3 -> {
                        op = "resumeChosen"
                        val st = ctl.getState()
                        ctl.onResumeChosen()
                        if (st == Id.SAVE_MENU) hit("resumeRejected")
                        if (ctl.getState() != st) fail("C6 Resume accepted")
                    }
                    else -> { op = "resumeTap"; ctl.onResumeTapped() }
                }
                drain()
                checkLost(frozen)
                if (r.rec.calls.count { it == "start" } != starts) fail("C6 start() after the loss")
            }
            step++
            op = "summaryDone"
            ctl.onSummaryDone()
            checkLost(frozen)
            if (ctl.getState() != Id.SAVE_MENU) fail("C7 Save menu not reached")
            val save = rng.bool()
            if (rng.next() % 4 == 0) {
                step++
                op = if (save) "saveFails" else "discardFails"
                r.rec.failNext = true
                val ok = if (save) ctl.onSaveChosen() else ctl.onDiscardConfirmed()
                if (ok) fail("C7 failed $op reported success")
                checkLost(frozen)
                if (ctl.getState() != Id.SAVE_MENU) fail("C7 failure left the Save menu")
            }
            step++
            op = if (save) "save" else "discard"
            val ok = if (save) ctl.onSaveChosen() else ctl.onDiscardConfirmed()
            if (!ok) fail("C7 $op failed")
            if (ctl.getState() != Id.PRE_MATCH || ctl.endReason() != null) fail("C7 not back to PreMatch")
            if (r.rec.calls.last() != op) fail("C7 last recorder call ${r.rec.calls.last()}")
            hit(op)
            drain()
        }

        fun match() {
            val target = rng.pick(IN_MATCH)
            val knockout = target == Id.FULL_TIME || target == Id.SHOOTOUT || rng.bool()
            val minPeriods = if (target == Id.HALFTIME) 2 else 1
            ctl.applyKnockout(knockout)
            ctl.applyNumPeriods(rng.intIn(minPeriods, 4))
            ctl.applyScoreEnabled(rng.next() % 4 != 0)
            if (rng.bool()) lose()
            step++
            op = "kickoff"
            ctl.onButton()
            if (ctl.getState() != Id.PLAYING) fail("kickoff")
            drain()
            var n = 0
            while (true) {
                val st = ctl.getState()
                val atTarget = st == target && rng.next() % 2 == 0
                val random = st in IN_MATCH && rng.next() % (if (target == Id.SHOOTOUT) 30 else 12) == 0
                if (atTarget || random || n >= MAX_STEPS) break
                drive(target)
                n++
            }
            step++
            lose()
            matchesLost++
            afterLoss()
            if (ctl.lostCount() != matchesLost) fail("C5 lostCount ${ctl.lostCount()} != Matches lost $matchesLost")
        }

        fun run() {
            repeat(rng.intIn(1, 2)) { match() }
            if (rng.bool()) lose() // PRE_MATCH after Save/Discard
        }
    }

    @Test
    fun recorderLost() {
        val hits = mutableMapOf<String, Int>()
        for (i in 0 until ITERATIONS) Run(SEED_BASE + i, hits).run()
        val required = IN_MATCH.map { it.name } +
            listOf("PRE_MATCH", "repeat", "resumeRejected", "save", "discard")
        val gaps = required.filter { (hits[it] ?: 0) < MIN_HITS }
        println("Property 6 coverage: $hits")
        assertTrue(gaps.isEmpty(), "coverage below $MIN_HITS for $gaps: $hits")
    }
}
