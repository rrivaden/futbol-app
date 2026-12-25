package futbol.core.record
// Feature: multi-platform-watch-apps, Property 3: Match_Record round-trip and validity
//
// For random finished Matches, the built record passes the validator and decode(encode(r)) == r.
// Each iteration drives the real MatchController (FakeTime, fakes) with random kickoff settings
// (Half length, ET length, Knockout, Score, Position; Number of Periods is forced to 2, F28),
// random intents and random metrics, until Summary through one of the end paths (STOPPED,
// FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT, LOST), sometimes after a Resume from the Save
// menu. A random route and HR sample log (some samples outside the Match, out of range, unsorted)
// is then built into a record with MatchRecordBuilder. Clauses:
//   C1 Input.from(controller) is non-null at Summary.
//   C2 MatchRecordValidator accepts encode(r) (no rule fails).
//   C3 decode(encode(r)) == Ok(r).
//   C4 The record carries the controller's read model: end reason, kickoff settings, Period
//      numbers 1..k of periodTimes, score present iff scoreOn and equal to the controller score,
//      shootout present iff a Shootout was played with the controller's kicks in order.
//   C5 route and hr hold only samples inside [start, end], sorted by time, within the item
//      limits; hr equals the in-range in-Match samples sorted by time.
//   C7 The record totals equal the live Summary totals at Save: Playing Time, Sideline and
//      Elapsed from the controller, distance, maximum speed, calories and the HR pair from the
//      controller's metrics snapshot (null when out of the record's range or avg > max).
//   C8 At the same moment, the totals page of SummaryModel.fromRecord(r) equals the totals page
//      of the live SummaryModel.build; a snapshot value outside the record's range shows as the
//      record's null ("--"). The in-range case occurs at least MIN_HITS times.
//   C6 Every end path, the Resume path and the C8 in-range case occur at least MIN_HITS times.
// The second half of Property 3 (shared valid fixtures decode, invalid ones are rejected with
// their stated rule) is MatchRecordFixtureTest (task 4.11).
// A direct generator of random valid records (not through the controller) also checks C2, C3.
// The first GENERATED records are written to shared/fixtures/match-record/generated/ as
// generated-NNN.json (the old generated-*.json cleared first) for task 7.7.
// **Validates: Requirements 9.1, 9.6**
import futbol.core.Format
import futbol.core.MatchState.EndReason
import futbol.core.UnitSystem
import futbol.core.present.Labels
import futbol.core.present.SummaryModel
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.FakeTime
import futbol.core.testfakes.Prng
import java.io.File
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

class MatchRecordPropertyTest {
    private companion object {
        const val SEED_BASE = 93000
        const val ITERATIONS = 200
        const val MAX_STEPS = 250
        const val MIN_HITS = 5
        const val GENERATED = 12
        /** Match span budget, below the 6 h record limit (see the report on longer Matches). */
        const val MAX_SPAN_MS = 5L * 3600_000L
    }

    private fun uuid(seed: Int) = "00000000-0000-4000-8000-%012d".format(seed)

    private class Run(val seed: Int) {
        val rng = Prng(seed)
        val r = ControllerRig(startMs = 1000L)
        val ctl = r.ctl
        var step = 0
        var op = "init"
        var resumed = false
        var dist = 0.0
        var cal = 0

        fun die(msg: String): Nothing =
            kotlin.test.fail("seed $seed step $step op $op state ${ctl.getState()} reason ${ctl.endReason()}: $msg")

        fun metrics() {
            val m = r.met
            m.hr = when (rng.next() % 10) {
                0 -> null
                1 -> rng.intIn(0, 300)
                else -> rng.intIn(60, 200)
            }
            m.avgHr = rng.intIn(60, 180)
            m.maxHr = rng.intIn(150, 210)
            dist += rng.intIn(0, 80)
            m.distanceM = if (rng.next() % 12 == 0) null else dist
            m.speedMps = when (rng.next() % 8) {
                0 -> null
                1 -> rng.intIn(0, 2000) / 100.0
                else -> rng.intIn(0, 900) / 100.0
            }
            cal += rng.intIn(0, 10)
            m.calories = if (rng.next() % 15 == 0) null else cal
        }

        fun elapsed(): Long = r.time.nowMs() - 1000L

        fun tickFor(maxSec: Int) {
            if (elapsed() > MAX_SPAN_MS - 3600_000L) return
            metrics()
            r.time.advance(1000L * (1 + rng.next() % maxSec))
            ctl.tick()
        }

        fun kickoff() {
            ctl.applyHalfLength(rng.intIn(1, 60))
            ctl.applyEtLength(rng.intIn(1, 60))
            ctl.applyKnockout(rng.bool())
            ctl.applyScoreEnabled(rng.bool())
            ctl.applyPosition(rng.intIn(0, 4))
            ctl.applyNumPeriods(2)
            metrics()
            op = "kickoff"
            ctl.onButton()
            if (ctl.getState() != Id.PLAYING) die("kickoff did not start the Match")
        }

        /** One random intent valid for the current state. */
        fun drive() {
            step++
            if (rng.next() % 80 == 0) { op = "recorderLost"; ctl.onRecorderLost(); return }
            when (ctl.getState()) {
                Id.PLAYING -> when (rng.next() % 9) {
                    0, 1, 2 -> { op = "tick"; tickFor(900) }
                    3 -> { op = "goal"; ctl.onGoal(rng.bool()) }
                    4 -> { op = "undoGoal"; ctl.onUndoGoal() }
                    5 -> { op = "lock"; ctl.setLocked(rng.bool()) }
                    6 -> { op = "pause"; ctl.onButton() }
                    else -> { op = "endHalf"; ctl.setLocked(false); ctl.onEndHalfConfirmed() }
                }
                Id.PAUSED -> when (rng.next() % 6) {
                    0, 1 -> { op = "tick"; tickFor(240) }
                    2 -> { op = "resume"; ctl.onButton() }
                    3 -> { op = "resumeTap"; ctl.setLocked(false); ctl.onResumeTapped() }
                    else -> { op = "stopTap"; ctl.setLocked(false); ctl.onStopTapped() }
                }
                Id.HALFTIME -> when (rng.next() % 5) {
                    0, 1 -> { op = "tick"; tickFor(300) }
                    2 -> { op = "lock"; ctl.setLocked(rng.bool()) }
                    3 -> { op = "nextPeriod"; ctl.setLocked(false); ctl.onButton() }
                    else -> { op = "endMatch"; ctl.setLocked(false); ctl.onEndMatchConfirmed() }
                }
                Id.FULL_TIME -> when (rng.next() % 4) {
                    0 -> { op = "tick"; tickFor(60) }
                    1 -> { op = "extraTime"; ctl.onExtraTimeChosen() }
                    2 -> { op = "penalties"; ctl.onPenaltiesChosen() }
                    else -> { op = "endMatch"; ctl.onFullTimeEndMatch() }
                }
                Id.SHOOTOUT -> when (rng.next() % 7) {
                    0 -> { op = "tick"; tickFor(60) }
                    1, 2, 3, 4 -> { op = "kick"; ctl.setLocked(false); ctl.onKick(rng.bool(), rng.bool()) }
                    5 -> { op = "undoKick"; ctl.onUndoKick() }
                    else -> { op = "endShootout"; ctl.onEndShootoutConfirmed() }
                }
                else -> die("drive from ${ctl.getState()}")
            }
        }

        /** Plays to Summary; returns false when it has to force the end with onRecorderLost(). */
        fun playToSummary() {
            while (ctl.getState() != Id.SUMMARY) {
                if (step >= MAX_STEPS || elapsed() > MAX_SPAN_MS - 3600_000L) {
                    op = "forcedLost"; ctl.onRecorderLost()
                    if (ctl.getState() != Id.SUMMARY) die("onRecorderLost did not reach Summary")
                    return
                }
                drive()
            }
        }

        fun play() {
            kickoff()
            playToSummary()
            // Sometimes Resume from the Save menu once and end again.
            if (!resumed && ctl.endReason() != EndReason.LOST && rng.next() % 4 == 0) {
                tickFor(60)
                op = "summaryDone"; ctl.onSummaryDone()
                if (ctl.getState() != Id.SAVE_MENU) die("Summary done did not open the Save menu")
                tickFor(60)
                op = "resumeChosen"; ctl.onResumeChosen()
                if (ctl.getState() != Id.SUMMARY && ctl.getState() != Id.SAVE_MENU) {
                    resumed = true
                    playToSummary()
                }
            }
        }
    }

    private fun sampleLog(rng: Prng, start: Long, end: Long): Pair<List<RoutePoint>, List<HrSample>> {
        val span = (end - start).coerceAtLeast(1L)
        fun time(): Long = start - 60_000L + (rng.next().toLong() % (span + 120_000L))
        val route = List(rng.intIn(0, 120)) {
            RoutePoint(
                epochMs = time(),
                lat = 40.0 + rng.intIn(-1000, 1000) / 1e6,
                lon = -3.7 + rng.intIn(-1000, 1000) / 1e6,
                accuracyM = if (rng.next() % 10 == 0) null else rng.intIn(0, 8000) / 100.0,
                speedMps = when (rng.next() % 5) {
                    0 -> null
                    1 -> rng.intIn(-200, 2000) / 100.0
                    2 -> Double.NaN
                    else -> rng.intIn(0, 900) / 100.0
                },
            )
        }
        val hr = List(rng.intIn(0, 150)) { HrSample(time(), rng.intIn(0, 300)) }
        return route to hr
    }

    @Test
    fun builtRecordsAreValidAndRoundTrip() {
        val hits = HashMap<String, Int>()
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        val outDir = File(shared, "fixtures/match-record/generated")
        // Clear only the Android records: the apple-*.json records of the Apple_Core stay for
        // CrossCoreRecordTest (task 7.7).
        outDir.mkdirs()
        outDir.listFiles { f -> f.name.startsWith("generated-") && f.name.endsWith(".json") }?.forEach { it.delete() }
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val run = Run(seed)
            run.play()
            val ctl = run.ctl
            fun failAt(msg: String): Nothing = run.die(msg)
            val reason = ctl.endReason() ?: failAt("Summary with no end reason")
            hits[reason.name] = (hits[reason.name] ?: 0) + 1
            if (run.resumed) hits["RESUMED"] = (hits["RESUMED"] ?: 0) + 1
            val speed = if (run.rng.bool()) null else List(run.rng.intIn(0, 40)) {
                MatchRecordBuilder.SpeedSample(
                    FakeTime.DEFAULT_EPOCH_MS + run.rng.next().toLong() % (run.elapsed() + 1),
                    run.rng.intIn(-100, 2000) / 100.0,
                )
            }
            // Save happens with the Summary on screen, so at least one tick has run since the
            // last intent: the live page's snapshot (updated per tick) then equals lastMetrics
            // (updated per read), which the record reads (C7, C8).
            ctl.tick()
            // C1
            val input = MatchRecordBuilder.Input.from(ctl, uuid(seed), MatchRecord.APP_WEAR, "0.1.0")
                ?: failAt("C1 no builder input at Summary")
            val start = input.kickoffEpochMs
            val end = start + (input.summaryEntryNowMs - input.kickoffNowMs)
            val (route, hr) = sampleLog(run.rng, start, end)
            val rec = MatchRecordBuilder.build(input, route, hr, speed)
            val bytes = MatchRecordCodec.encode(rec)
            // C2
            val v = MatchRecordValidator.validateBytes(bytes)
            if (v is MatchRecordValidator.Result.Invalid) {
                failAt("C2 rule ${v.rule}: ${bytes.decodeToString().take(2000)}")
            }
            // C3
            val d = MatchRecordCodec.decode(bytes)
            if (d != MatchRecordCodec.Decoded.Ok(rec)) failAt("C3 decode(encode(r)) = $d, r = $rec")
            // C4
            if (rec.endReason != reason.name) failAt("C4 end reason ${rec.endReason}")
            val ks = ctl.kickoffSettings()!!
            val rs = rec.settings
            if (rs != RecordSettings(ks.halfLen, ks.numPeriods, ks.etLen, ks.knockoutAtKickoff, ks.scoreOn, ks.position)) {
                failAt("C4 settings $rs vs $ks")
            }
            if (rec.periods.map { it.period } != ctl.periodTimes().map { it.period }.sorted()) {
                failAt("C4 periods ${rec.periods.map { it.period }}")
            }
            val sc = ctl.score()
            val wantScore = if (ks.scoreOn) TeamScore(sc?.home() ?: 0, sc?.away() ?: 0) else null
            if (rec.score != wantScore) failAt("C4 score ${rec.score} vs $wantScore")
            val kicks = ctl.shootoutKicks().map { ShootoutKick(it.home, it.scored) }
            if ((rec.shootout != null) != (ctl.shootout() != null)) failAt("C4 shootout presence")
            rec.shootout?.let { so ->
                hits["SHOOTOUT"] = (hits["SHOOTOUT"] ?: 0) + 1
                if (so.kicks != kicks) failAt("C4 kicks ${so.kicks} vs $kicks")
            }
            if (rec.periods.size > 2) hits["EXTRA_TIME"] = (hits["EXTRA_TIME"] ?: 0) + 1
            // C5
            if (rec.startEpochMs != start || rec.endEpochMs != end) failAt("C5 span ${rec.startEpochMs}..${rec.endEpochMs}")
            val rt = rec.route.map { it.epochMs }
            if (rt.any { it !in start..end } || rt != rt.sorted()) failAt("C5 route times $rt")
            if (rec.route.size > MatchRecordValidator.MAX_ITEMS || rec.hr.size > MatchRecordValidator.MAX_ITEMS) failAt("C5 item limit")
            val wantHr = hr.filter { it.epochMs in start..end && it.bpm in 20..250 }.sortedBy { it.epochMs }
            if (rec.hr != wantHr) failAt("C5 hr ${rec.hr} vs $wantHr")
            // C7
            val live = ctl.snapshot()
            val t = rec.totals
            fun want(v: Double?, lo: Double, hi: Double) = v?.takeIf { it in lo..hi }
            val a = live.avgHr?.takeIf { it in 20..250 }
            val x = live.maxHr?.takeIf { it in 20..250 }
            val pair = a != null && x != null && a <= x
            if (t.playingMs != ctl.totalPlayingMs() || t.sidelineMs != ctl.totalSidelineMs() || t.elapsedMs != ctl.summaryElapsedMs()) {
                failAt("C7 times ${t.playingMs}/${t.sidelineMs}/${t.elapsedMs} vs ${ctl.totalPlayingMs()}/${ctl.totalSidelineMs()}/${ctl.summaryElapsedMs()}")
            }
            if (t.distanceM != want(live.distanceM, 0.0, 50_000.0) || t.maxSpeedMps != want(live.maxSpeedMps, 0.0, 15.0) ||
                t.calories != want(live.calories?.toDouble(), 0.0, 10_000.0) ||
                t.avgHr != (if (pair) a else null) || t.maxHr != (if (pair) x else null)
            ) {
                failAt("C7 totals $t vs live $live")
            }
            // C8
            val liveTotals = SummaryModel.build(ctl, run.r.settings).pages[0] as SummaryModel.TotalsPage
            val storedTotals = SummaryModel.fromRecord(rec).pages[0] as SummaryModel.TotalsPage
            val inRange = want(live.distanceM, 0.0, 50_000.0) == live.distanceM &&
                want(live.maxSpeedMps, 0.0, 15.0) == live.maxSpeedMps &&
                want(live.calories?.toDouble(), 0.0, 10_000.0) == live.calories?.toDouble() &&
                (pair || (live.avgHr == null && live.maxHr == null))
            val wantTotals = if (inRange) liveTotals else liveTotals.copy(
                rows = liveTotals.rows.map { row ->
                    when (row.id) {
                        SummaryModel.RowId.DISTANCE -> row.copy(value = Labels.distanceText(t.distanceM, UnitSystem.METRIC))
                        SummaryModel.RowId.HR -> row.copy(value = Labels.hrText(t.avgHr, t.maxHr))
                        SummaryModel.RowId.MAX_SPEED -> row.copy(value = Labels.speedText(t.maxSpeedMps, UnitSystem.METRIC))
                        SummaryModel.RowId.CALORIES -> row.copy(value = Format.metric(t.calories, 0))
                        else -> row
                    }
                },
            )
            if (storedTotals != wantTotals) failAt("C8 totals page $storedTotals vs live $liveTotals")
            if (inRange) hits["C8_IN_RANGE"] = (hits["C8_IN_RANGE"] ?: 0) + 1
            if (i < GENERATED) File(outDir, "generated-%03d.json".format(i)).writeBytes(bytes)
        }
        // C6
        for (k in EndReason.values().map { it.name } + listOf("RESUMED", "SHOOTOUT", "EXTRA_TIME", "C8_IN_RANGE")) {
            assertTrue((hits[k] ?: 0) >= MIN_HITS, "C6 path $k hit ${hits[k] ?: 0} times: $hits")
        }
    }

    /** Random valid records built directly (not through the controller): C2 and C3. */
    @Test
    fun directValidRecordsRoundTrip() {
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + 50_000 + i
            val rng = Prng(seed)
            val rec = randomValidRecord(rng, uuid(seed))
            val bytes = MatchRecordCodec.encode(rec)
            val v = MatchRecordValidator.validateBytes(bytes)
            if (v is MatchRecordValidator.Result.Invalid) fail("seed $seed C2 rule ${v.rule}: $rec")
            val d = MatchRecordCodec.decode(bytes)
            if (d != MatchRecordCodec.Decoded.Ok(rec)) fail("seed $seed C3 decode(encode(r)) = $d, r = $rec")
        }
    }

    private fun randomValidRecord(rng: Prng, id: String): MatchRecord {
        val app = rng.pick(listOf(MatchRecord.APP_WEAR, MatchRecord.APP_WATCHOS, MatchRecord.APP_GARMIN))
        val watch = app != MatchRecord.APP_GARMIN
        val start = MatchRecordValidator.EPOCH_MIN + rng.next().toLong() * 1000L
        var t = start
        val n = rng.intIn(1, 4)
        fun optD(lo: Int, hi: Int, scale: Double): Double? = if (rng.bool()) null else rng.intIn(lo, hi) / scale
        val periods = (1..n).map { p ->
            t += rng.intIn(0, 600_000)
            val k = t
            val dur = rng.intIn(0, 3_600_000).toLong()
            t += dur + rng.intIn(0, 1000)
            val play = rng.intIn(0, dur.toInt()).toLong()
            val maxHr = if (rng.bool()) null else rng.intIn(20, 250)
            RecordPeriod(
                period = p, kickoffEpochMs = k, endEpochMs = t, durationMs = dur,
                stoppageMs = rng.intIn(0, dur.toInt()).toLong(), playingMs = play,
                sidelineMs = rng.intIn(0, (dur - play).toInt()).toLong(),
                distanceM = optD(0, 5_000_000, 100.0),
                avgHr = maxHr?.let { m -> if (rng.bool()) null else rng.intIn(20, m) },
                maxHr = maxHr, maxSpeedMps = optD(0, 1500, 100.0),
            )
        }
        val end = t + rng.intIn(0, 60_000)
        val half = rng.intIn(1, 60)
        val scoreOn = rng.bool()
        val kicks = List(rng.intIn(0, 40)) { ShootoutKick(rng.bool(), rng.bool()) }
            .let { ks -> ks.filter { it.home }.take(30) + ks.filter { !it.home }.take(30) }
        val shootout = if (rng.bool()) null else RecordShootout(
            kicks.count { it.home && it.scored }, kicks.count { !it.home && it.scored },
            if (!watch && rng.bool()) null else kicks,
        )
        fun times(c: Int) = List(c) { start + rng.next().toLong() % (end - start + 1) }.sorted()
        val tMax = if (rng.bool()) null else rng.intIn(20, 250)
        return MatchRecord(
            id = id, app = app,
            appVersion = if (rng.bool()) null else "1.${rng.intIn(0, 99)}",
            startEpochMs = start, endEpochMs = end,
            endReason = if (watch) rng.pick(EndReason.values().toList()).name else null,
            importRef = if (watch) null else ImportRef("fit-${rng.next()}"),
            settings = RecordSettings(half, 2, rng.intIn(1, half), rng.bool(), scoreOn, rng.intIn(0, 4)),
            periods = periods,
            totals = RecordTotals(
                playingMs = periods.sumOf { it.playingMs }, sidelineMs = periods.sumOf { it.sidelineMs },
                elapsedMs = end - start, distanceM = optD(0, 5_000_000, 100.0),
                avgHr = tMax?.let { m -> rng.intIn(20, m) }, maxHr = tMax,
                maxSpeedMps = optD(0, 1500, 100.0), calories = optD(0, 1_000_000, 100.0),
            ),
            score = if (scoreOn) TeamScore(rng.intIn(0, 255), rng.intIn(0, 255)) else null,
            shootout = shootout,
            route = times(rng.intIn(0, 50)).map {
                RoutePoint(
                    it, rng.intIn(-90_000_000, 90_000_000) / 1e6, rng.intIn(-180_000_000, 180_000_000) / 1e6,
                    if (!watch && rng.bool()) null else rng.intIn(0, 5000) / 100.0,
                    optD(0, 1500, 100.0),
                )
            },
            hr = times(rng.intIn(0, 50)).map { HrSample(it, rng.intIn(20, 250)) },
        )
    }
}
