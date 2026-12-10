// Feature: multi-platform-watch-apps, Property 2: Journal round-trip
package futbol.core.journal

import futbol.core.MatchController
import futbol.core.MatchState.Id
import futbol.core.PeriodStats
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * Property 2 (design "Testing Strategy", "Match_Journal and recovery"): for random intent
 * sequences, `restore(journal)` gives the same state, Period, clock, Playing and Sideline time,
 * score, Shootout and closed `PeriodStats` as the live controller.
 *
 * Each iteration plays a random Match (random settings, intents, ticks, metrics, goals,
 * Sideline, kicks, recorderLost) on a live rig and cuts it at a random step in a target in-Match
 * state. A fresh PreMatch controller is restored from the live journal at the live time (a
 * process restart: new ports, the platform workout still recording, the recorder's createdAt
 * from the kickoff entry, as `MatchExecutor.Rig.restart`). Clauses checked:
 *  - C1 read model equal right after restore (open-Period and stop-closed Period avg/max HR and
 *    max speed excluded: documented loss; Periods closed by `endHalfConfirmed` compare exactly,
 *    also after a resume reopens them in the tail);
 *  - C2 replay is silent: no cue, no recorder lifecycle call, no append, one updateFacts,
 *    overlay counters not raised again;
 *  - C3 the same random tail on both controllers gives the same read model, recorder calls,
 *    facts, GPS state, cues and overlay counter deltas (no duplicate alert) and journal after
 *    every step.
 *
 * No JournalEntry JSON codec exists in the Core (the adapters own the file format), so entries
 * are passed as objects.
 *
 * **Validates: Requirement 4.8**
 */
class JournalRoundTripPropertyTest {
    private val iterations = 140
    private val seedBase = 0x4A10_0000

    private val inMatch = listOf(Id.PLAYING, Id.PAUSED, Id.HALFTIME, Id.FULL_TIME, Id.SHOOTOUT, Id.SUMMARY, Id.SAVE_MENU)

    /** One generated step, applied identically to every rig. */
    private sealed class Step {
        abstract val label: String

        /** [n] 1 s ticks with per-second metrics (distance delta, HR, speed). */
        class Tick(val n: Int, val metrics: List<Triple<Double, Int?, Double>>) : Step() {
            override val label: String get() = "tick x$n"
        }

        /** An intent [delayMs] after the last step. */
        class Intent(override val label: String, val delayMs: Long, val fn: (MatchController) -> Unit) : Step()
    }

    private fun apply(step: Step, r: ControllerRig) {
        when (step) {
            is Step.Tick -> for ((dd, hr, sp) in step.metrics) {
                r.time.advance(1000L)
                r.met.distanceM = (r.met.distanceM ?: 0.0) + dd
                r.met.hr = hr
                r.met.speedMps = sp
                r.ctl.tick()
            }
            is Step.Intent -> {
                r.time.advance(step.delayMs)
                step.fn(r.ctl)
            }
        }
    }

    private fun settingStep(p: Prng, d: Long): Step.Intent = when (p.intIn(0, 7)) {
        0 -> p.pick(listOf<Any?>(1, 1, 2, 3, 0, "x")).let { v -> Step.Intent("halfLen=$v", d) { it.applyHalfLength(v) } }
        1 -> p.pick(listOf<Any?>(1, 2, 2, 3, 4, 0)).let { v -> Step.Intent("numPeriods=$v", d) { it.applyNumPeriods(v) } }
        2 -> p.pick(listOf<Any?>(1, 1, 2, 99)).let { v -> Step.Intent("etLen=$v", d) { it.applyEtLength(v) } }
        3 -> p.bool().let { v -> Step.Intent("knockout=$v", d) { it.applyKnockout(v) } }
        4 -> p.bool().let { v -> Step.Intent("scoreOn=$v", d) { it.applyScoreEnabled(v) } }
        5 -> p.intIn(0, 5).let { v -> Step.Intent("position=$v", d) { it.applyPosition(v) } }
        6 -> p.bool().let { v -> Step.Intent("clockDown=$v", d) { it.applyClockDown(v) } }
        else -> p.pick(listOf<Any?>(null, 150, 190, 99)).let { v -> Step.Intent("maxHr=$v", d) { it.applyMaxHr(v) } }
    }

    private fun anyIntent(p: Prng, d: Long): Step.Intent {
        val h = p.bool()
        val s = p.bool()
        return when (p.intIn(0, 22)) {
            0 -> Step.Intent("button", d) { it.onButton() }
            1 -> Step.Intent("resumeTap", d) { it.onResumeTapped() }
            2 -> Step.Intent("stopTap", d) { it.onStopTapped() }
            3 -> Step.Intent("summaryDone", d) { it.onSummaryDone() }
            4 -> Step.Intent("endHalfConfirmed", d) { it.onEndHalfConfirmed() }
            5 -> Step.Intent("fullTimeEndMatch", d) { it.onFullTimeEndMatch() }
            6 -> Step.Intent("extraTime", d) { it.onExtraTimeChosen() }
            7 -> Step.Intent("penalties", d) { it.onPenaltiesChosen() }
            8 -> Step.Intent("kick($h,$s)", d) { it.onKick(h, s) }
            9 -> Step.Intent("undoKick", d) { it.onUndoKick() }
            10 -> Step.Intent("endShootoutConfirmed", d) { it.onEndShootoutConfirmed() }
            11 -> Step.Intent("endMatchConfirmed", d) { it.onEndMatchConfirmed() }
            12 -> Step.Intent("resume", d) { it.onResumeChosen() }
            13 -> Step.Intent("save", d) { it.onSaveChosen() }
            14 -> Step.Intent("discard", d) { it.onDiscardConfirmed() }
            15 -> Step.Intent("goal($h)", d) { it.onGoal(h) }
            16 -> Step.Intent("undoGoal", d) { it.onUndoGoal() }
            17 -> Step.Intent("lock($h)", d) { it.setLocked(h) }
            18 -> Step.Intent("recorderLost", d) { it.onRecorderLost() }
            else -> settingStep(p, d)
        }
    }

    /** A step biased towards the intents that move a Match on from [state]. */
    private fun gen(p: Prng, c: MatchController): Step {
        val state = c.getState()
        val ticking = state == Id.PLAYING || state == Id.PAUSED || state == Id.HALFTIME
        if ((ticking && p.intIn(0, 99) < 55) || (!ticking && p.intIn(0, 99) < 12)) {
            val n = p.intIn(1, 40)
            val ms = List(n) {
                val hr = if (p.intIn(0, 9) == 0) null else p.intIn(70, 195)
                Triple(p.intIn(0, 6).toDouble(), hr, p.intIn(0, 80) / 10.0)
            }
            return Step.Tick(n, ms)
        }
        val d = p.intIn(0, 999).toLong()
        if (p.intIn(0, 9) == 0) return anyIntent(p, d)
        if (p.intIn(0, 59) == 0 && state != Id.PRE_MATCH) return Step.Intent("recorderLost", d) { it.onRecorderLost() }
        val h = p.bool()
        val s = p.bool()
        val opts: List<Step.Intent> = when (state) {
            Id.PRE_MATCH -> listOf(settingStep(p, d), settingStep(p, d), Step.Intent("button", d) { it.onButton() })
            Id.PLAYING -> listOf(
                Step.Intent("button", d) { it.onButton() },
                Step.Intent("goal($h)", d) { it.onGoal(h) },
                Step.Intent("undoGoal", d) { it.onUndoGoal() },
                Step.Intent("lock($h)", d) { it.setLocked(h) },
                Step.Intent("endHalfConfirmed", d) { it.onEndHalfConfirmed() },
                Step.Intent("endHalfConfirmed", d) { it.onEndHalfConfirmed() },
                Step.Intent("stopTap", d) { it.onStopTapped() },
                settingStep(p, d),
            )
            Id.PAUSED -> listOf(
                Step.Intent("resumeTap", d) { it.onResumeTapped() },
                Step.Intent("button", d) { it.onButton() },
                Step.Intent("goal($h)", d) { it.onGoal(h) },
                Step.Intent("lock($h)", d) { it.setLocked(h) },
                Step.Intent("endHalfConfirmed", d) { it.onEndHalfConfirmed() },
                Step.Intent("stopTap", d) { it.onStopTapped() },
                Step.Intent("endMatchConfirmed", d) { it.onEndMatchConfirmed() },
                settingStep(p, d),
            )
            Id.HALFTIME -> listOf(
                Step.Intent("button", d) { it.onButton() },
                Step.Intent("button", d) { it.onButton() },
                Step.Intent("lock($h)", d) { it.setLocked(h) },
                Step.Intent("stopTap", d) { it.onStopTapped() },
                settingStep(p, d),
            )
            Id.FULL_TIME -> listOf(
                Step.Intent("fullTimeEndMatch", d) { it.onFullTimeEndMatch() },
                Step.Intent("extraTime", d) { it.onExtraTimeChosen() },
                Step.Intent("penalties", d) { it.onPenaltiesChosen() },
                Step.Intent("penalties", d) { it.onPenaltiesChosen() },
                settingStep(p, d),
            )
            Id.SHOOTOUT -> listOf(
                Step.Intent("kick($h,$s)", d) { it.onKick(h, s) },
                Step.Intent("kick($h,$s)", d) { it.onKick(h, s) },
                Step.Intent("kick($h,$s)", d) { it.onKick(h, s) },
                Step.Intent("undoKick", d) { it.onUndoKick() },
                Step.Intent("lock($h)", d) { it.setLocked(h) },
                Step.Intent("endShootoutConfirmed", d) { it.onEndShootoutConfirmed() },
            )
            Id.SUMMARY -> listOf(
                Step.Intent("summaryDone", d) { it.onSummaryDone() },
                Step.Intent("summaryDone", d) { it.onSummaryDone() },
                Step.Intent("resume", d) { it.onResumeChosen() },
                settingStep(p, d),
            )
            Id.SAVE_MENU -> listOf(
                Step.Intent("save", d) { it.onSaveChosen() },
                Step.Intent("discard", d) { it.onDiscardConfirmed() },
                Step.Intent("resume", d) { it.onResumeChosen() },
            )
        }
        return p.pick(opts)
    }

    /** A process restart of [live]: fresh ports and controller restored from its journal at its time. */
    private fun restart(live: ControllerRig): ControllerRig {
        val r = ControllerRig(startMs = 1000L)
        r.time.now = live.time.now
        r.met.distanceM = live.met.distanceM
        r.met.hr = live.met.hr
        r.met.speedMps = live.met.speedMps
        // The platform workout survives the process (design "Match_Journal and recovery").
        val spec = live.rec.createdFields
        if (live.rec.isRecording() && spec != null) {
            r.rec.create(spec)
            r.rec.start()
        }
        r.rec.calls.clear()
        r.rec.createdAtMs = live.journal.entries.firstOrNull()?.t
        r.journal.entries.addAll(live.journal.entries)
        assertTrue(r.ctl.restore(r.journal.readAll() ?: emptyList(), r.time.now), "restore refused")
        return r
    }

    private fun PeriodStats.lossy() = copy(avgHr = null, maxHr = null, maxSpeedMps = null)

    /** Journal entries without the values that differ by design (recorder timer, lossy HR and its accumulators). */
    private fun norm(e: List<JournalEntry>) = e.map { it.copy(m = it.m?.copy(timerTimeMs = null), stats = it.stats?.lossy(), samples = null) }

    private class Base(r: ControllerRig) {
        val calls = r.rec.calls.size
        val updateFacts = r.rec.updateFactsCount
        val cues = cues(r)
        val alertCount = r.ctl.alertCount()
        val decided = r.ctl.decidedCount()
        val lost = r.ctl.lostCount()

        companion object {
            fun cues(r: ControllerRig) = listOf(
                r.alr.endOfHalfCount, r.alr.goalTickCount, r.alr.shootoutDecidedCount,
                r.alr.sidelineOnCount, r.alr.sidelineOffCount,
            )
        }
    }

    /**
     * Read model of [a] and [b] equal. Periods listed in [exact] (indices into the stats at the
     * cut, closed by an `endHalfConfirmed` entry carrying the record and its HR/speed
     * accumulators, also after a resume reopens and recloses them) and Periods that started
     * after the cut compare exactly; the other Periods present at the cut
     * compare without avg/max HR and max speed (documented loss).
     */
    private fun assertSameModel(a: ControllerRig, b: ControllerRig, cutStats: List<PeriodStats>?, exact: Set<Int>, ctx: () -> String) {
        val x = a.ctl
        val y = b.ctl
        fun <T> eq(name: String, u: T, v: T) = assertEquals(u, v, "${ctx()}: $name")
        eq("state", x.getState(), y.getState())
        eq("period", x.getPeriod(), y.getPeriod())
        eq("endReason", x.endReason(), y.endReason())
        eq("clockMs", x.clockMs(), y.clockMs())
        eq("stoppageMs", x.stoppageMs(), y.stoppageMs())
        eq("halftimeMs", x.halftimeMs(), y.halftimeMs())
        eq("home", x.homeScore(), y.homeScore())
        eq("away", x.awayScore(), y.awayScore())
        eq("locked", x.isLocked(), y.isLocked())
        eq("numPeriods", x.numPeriods(), y.numPeriods())
        eq("periodLengthMs", x.periodLengthMs(), y.periodLengthMs())
        eq("etPlayed", x.etPlayed(), y.etPlayed())
        eq("breakKind", x.breakKind(), y.breakKind())
        eq("endHalfDue", x.endHalfDue(), y.endHalfDue())
        eq("offersExtraTime", x.offersExtraTime(), y.offersExtraTime())
        eq("shootoutKicks", x.shootoutKicks(), y.shootoutKicks())
        eq("periodTimes", x.periodTimes(), y.periodTimes())
        eq("kickoffNowMs", x.kickoffNowMs(), y.kickoffNowMs())
        eq("kickoffEpochMs", x.kickoffEpochMs(), y.kickoffEpochMs())
        eq("kickoffSettings", x.kickoffSettings(), y.kickoffSettings())
        eq("summaryEntryNowMs", x.summaryEntryNowMs(), y.summaryEntryNowMs())
        eq("totalPlayingMs", x.totalPlayingMs(), y.totalPlayingMs())
        eq("totalSidelineMs", x.totalSidelineMs(), y.totalSidelineMs())
        eq("periodPlayingMs", x.periodPlayingMs(), y.periodPlayingMs())
        eq("periodSidelineMs", x.periodSidelineMs(), y.periodSidelineMs())
        if (x.getState() == Id.SUMMARY || x.getState() == Id.SAVE_MENU) {
            eq("summaryElapsedMs", x.summaryElapsedMs(), y.summaryElapsedMs())
        }
        val sa = a.settings
        val sb = b.settings
        eq(
            "settings",
            listOf(sa.halfLength(), sa.numPeriods(), sa.etLength(), sa.knockout(), sa.scoreEnabled(), sa.position(), sa.clockDown(), sa.maxHr()),
            listOf(sb.halfLength(), sb.numPeriods(), sb.etLength(), sb.knockout(), sb.scoreEnabled(), sb.position(), sb.clockDown(), sb.maxHr()),
        )
        val ps = x.periodStats()
        val qs = y.periodStats()
        eq("periodStats size", ps.size, qs.size)
        for (i in ps.indices) {
            val strict = cutStats == null || i >= cutStats.size || i in exact
            if (strict) eq("period ${i + 1} stats", ps[i], qs[i]) else eq("period ${i + 1} stats (lossy)", ps[i].lossy(), qs[i].lossy())
        }
    }

    @Test
    fun restoreFromTheJournalMatchesTheLiveMatchAndContinuesIdentically() {
        val cutStates = mutableMapOf<Id, Int>()
        var tailSteps = 0
        var restores = 0
        for (it in 0 until iterations) {
            val seed = seedBase + it
            val p = Prng(seed)
            val target = inMatch[it % inMatch.size]
            val live = ControllerRig(scoreOn = p.intIn(0, 3) != 0)
            live.met.distanceM = 0.0
            live.ctl.applyHalfLength(p.intIn(1, 2))
            live.ctl.applyEtLength(1)
            if (p.intIn(0, 9) < 6) live.ctl.applyKnockout(true)
            if (p.intIn(0, 4) == 0) live.ctl.applyNumPeriods(p.pick(listOf(1, 3, 4)))
            val history = ArrayList<String>()
            var stepNo = 0
            var cutAt = -1
            val minSteps = p.intIn(0, 30)
            fun ctx(extra: String) = "seed=$seed iter=$it target=$target cut=$cutAt step=$stepNo $extra; last ops=${history.takeLast(12)}"
            try {
                // Live play up to the cut: the target state after minSteps, or any in-Match state at the budget.
                while (true) {
                    val st = live.ctl.getState()
                    if (stepNo >= minSteps && st == target && live.journal.entries.isNotEmpty()) break
                    if (stepNo >= 1500 && st in inMatch && live.journal.entries.isNotEmpty()) break
                    if (stepNo >= 3000) fail(ctx("no in-Match cut reached"))
                    val s = gen(p, live.ctl)
                    history.add(s.label)
                    apply(s, live)
                    stepNo++
                }
                cutAt = stepNo
                val cutState = live.ctl.getState()
                cutStates[cutState] = (cutStates[cutState] ?: 0) + 1
                val cutStats = live.ctl.periodStats()
                val closedRecords = live.journal.entries.mapNotNull { e -> e.stats }
                val exact = cutStats.indices.filter { i -> closedRecords.any { r -> r == cutStats[i] } }.toSet()
                val liveBase = Base(live)

                val r = restart(live)
                restores++
                // C1: read model equal right after restore.
                assertSameModel(live, r, cutStats, exact) { ctx("after restore in $cutState") }
                // C2: replay is silent and appends nothing.
                assertEquals(listOf(0, 0, 0, 0, 0), Base.cues(r), ctx("cue during replay"))
                assertTrue(r.rec.calls.isEmpty(), ctx("recorder call during replay ${r.rec.calls}"))
                assertEquals(0, r.journal.appendCount, ctx("append during replay"))
                assertEquals(norm(live.journal.entries), norm(r.journal.entries), ctx("journal changed by replay"))
                assertEquals(1, r.rec.updateFactsCount, ctx("updateFacts on reconcile"))
                assertGps(live, r) { ctx("GPS after reconcile") }
                assertEquals(0, r.ctl.decidedCount(), ctx("decided overlay raised again"))
                assertEquals(0, r.ctl.lostCount(), ctx("lost toast raised again"))
                val rBase = Base(r)

                // C3: the same random tail on both.
                val tail = p.intIn(20, 160)
                var kickedAgain = false
                var ticked = false
                for (k in 0 until tail) {
                    val s = gen(p, live.ctl)
                    history.add(s.label)
                    val kickoffBefore = live.ctl.kickoffNowMs()
                    apply(s, live)
                    apply(s, r)
                    stepNo++
                    if (live.ctl.kickoffNowMs() != kickoffBefore && live.ctl.kickoffNowMs() != null) {
                        kickedAgain = true
                    }
                    if (s is Step.Tick) ticked = true
                    tailSteps++
                    val c = { ctx("tail ${s.label}") }
                    assertSameModel(live, r, if (kickedAgain) null else cutStats, exact, c)
                    assertEquals(live.rec.calls.drop(liveBase.calls), r.rec.calls.drop(rBase.calls), c())
                    assertEquals(
                        Base.cues(live).zip(liveBase.cues) { u, v -> u - v },
                        Base.cues(r).zip(rBase.cues) { u, v -> u - v },
                        "${c()}: cue deltas (duplicate or missing alert)",
                    )
                    assertEquals(live.ctl.alertCount() - liveBase.alertCount, r.ctl.alertCount() - rBase.alertCount, "${c()}: alertCount delta")
                    assertEquals(live.ctl.decidedCount() - liveBase.decided, r.ctl.decidedCount() - rBase.decided, "${c()}: decidedCount delta")
                    assertEquals(live.ctl.lostCount() - liveBase.lost, r.ctl.lostCount() - rBase.lost, "${c()}: lostCount delta")
                    assertEquals(norm(live.journal.entries), norm(r.journal.entries), "${c()}: journal")
                    assertGps(live, r, c)
                    if (ticked) {
                        assertEquals(live.rec.facts, r.rec.facts, "${c()}: facts")
                        assertEquals(live.ctl.snapshot().copy(timerTimeMs = null), r.ctl.snapshot().copy(timerTimeMs = null), "${c()}: snapshot")
                    }
                }
            } catch (e: AssertionError) {
                throw AssertionError("Property 2 failed: ${e.message}", e)
            }
        }
        println("Property 2 journal round-trip: $iterations iterations, $restores restores, $tailSteps tail steps, cuts by state $cutStates")
        for (s in inMatch) assertTrue((cutStates[s] ?: 0) > 0, "no cut landed in $s: $cutStates")
    }

    /** GPS on in both or off in both. */
    private fun assertGps(a: ControllerRig, b: ControllerRig, ctx: () -> String) {
        assertEquals(a.gps.enabled, b.gps.enabled, "${ctx()}: GPS enabled")
    }
}
