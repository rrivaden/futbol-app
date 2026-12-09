package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.FakeTime
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerKnockoutOffPreservationTest.mc.
// Feature: extra-time-and-penalties, Property 9: Knockout off preserves today's Match
//
// For any regulation-only intent sequence with Knockout off from kickoff to Save, Discard or
// exit, the controller matches a reference model of the pre-extra-time controller after every
// step: state, Period, end reason, lock, clock, stoppage, halftime timer, settings, score,
// alerts, GPS calls, the recorder log, the session facts and the closed laps; the FieldSpec has
// knockoutFields false and the knockout facts stay null.
// **Validates: Requirements 1.10, 11.1, 11.3, 11.4, 11.5, 11.9 (extra-time-and-penalties)**
//
// Re-expressed (plan: "lifecycle log identical and knockout facts null"): the model log keeps
// the Garmin names and the field calls are filtered out before comparing with the Kotlin
// lifecycle log; the session field arguments are compared with the session facts
// (halfLen, numPeriods, position, home, away), which only the session push writes; the last
// lap field arguments are not compared at every step, because the Kotlin period/stoppage facts
// are shared with the live values; they are compared at every lap close (factsAtLapClose
// against the model's closed laps). The six Garmin watchdog splits (6 x 20 seeds) are one test.
class MatchControllerKnockoutOffPreservationTest {
    private companion object {
        const val ITERATIONS = 120
        const val RANDOM_STEPS = 32
        const val FINAL_STEPS = 8
        const val SEED = 90900
        const val OP_BUTTON = 0
        const val OP_RESUME_TAP = 1
        const val OP_STOP_TAP = 2
        const val OP_END_HALF = 3
        const val OP_END_MATCH = 4
        const val OP_SUMMARY_DONE = 5
        const val OP_RESUME = 6
        const val OP_SAVE = 7
        const val OP_DISCARD = 8
        const val OP_GOAL = 9
        const val OP_UNDO = 10
        const val OP_LOCK = 11
        const val OP_HALF_LEN = 12
        const val OP_ET_LEN = 13
        const val OP_NUM_PERIODS = 14
        const val OP_POSITION = 15
        const val OP_SCORE_ON = 16
        const val OP_CLOCK_DOWN = 17
        const val OP_TICK = 18
        const val OP_OVERRUN = 19
        const val OP_EXIT = 20
        const val OP_EXTRA_TIME = 21
        const val OP_PENALTIES = 22
        const val OP_KICK = 23
        const val OP_UNDO_KICK = 24
        const val OP_END_SHOOTOUT = 25
        const val OP_FT_END_MATCH = 26
        const val OP_ADVANCE = 27
        val NAMES = listOf(
            "button", "resumeTap", "stopTap", "endHalf", "endMatch", "summaryDone", "resumeChosen", "save", "discard",
            "goal", "undoGoal", "setLocked", "halfLength", "etLength", "numPeriods", "position", "scoreEnabled",
            "clockDown", "tick", "overrun", "appExit", "extraTime", "penalties", "kick", "undoKick", "endShootout",
            "fullTimeEndMatch", "advance",
        )
    }

    private class Rig(startMs: Long) {
        val r = ControllerRig(startMs = startMs)
        val ctl get() = r.ctl
        var lapIdx = 0
        var op = -1
        var arg: Any? = null
    }

    /** Reference model of the pre-extra-time controller and its port calls. */
    private class Model(private val time: FakeTime) {
        var state = Id.PRE_MATCH
        var period = 0
        var endReason: EndReason? = null
        var lockedOn = false
        var startFailed = false
        var clkAcc = 0L
        var clkStart = 0L
        var clkRun = false
        var alertFired = false
        var alerts = 0
        var goalTicks = 0
        var htStart: Long? = null
        var htHeld = 0L
        var hasScore = false
        var home = 0
        var away = 0
        val goals = ArrayList<Boolean>()
        var halfLen = 45
        var numPeriods = 2
        var position = 0
        var scoreSetting = true
        var clockDown = true
        var etLen = 15
        val calls = ArrayList<String>()
        val closedLaps = ArrayList<Pair<Int?, Int?>>()
        var lapPeriod: Int? = null
        var lapStop: Int? = null
        var sHalf: Int? = null
        var sNum: Int? = null
        var sPos: Int? = null
        var sHome: Int? = null
        var sAway: Int? = null
        var gpsOn = false
        var gpsEn = 0
        var gpsDis = 0
        var kickoffs = 0
        var halftimes = 0
        var finishes = 0
        var sessionsEnded = 0

        fun clock(): Long = if (clkRun) clkAcc + (time.nowMs() - clkStart) else clkAcc
        private fun clkStart() {
            if (!clkRun) {
                clkStart = time.nowMs()
                clkRun = true
            }
        }
        private fun clkStop() {
            if (clkRun) {
                clkAcc += time.nowMs() - clkStart
                clkRun = false
            }
        }
        private fun clkReset() {
            clkAcc = 0
            clkStart = 0
            clkRun = false
        }

        fun stoppageMs(): Long {
            val s = clock() - halfLen * 60000L
            return if (s > 0) s else 0
        }
        fun halftimeMs(): Long {
            val t = htStart
            return if (state == Id.HALFTIME && t != null) time.nowMs() - t else 0
        }
        fun inSession() = state != Id.PRE_MATCH
        fun inPeriod() = state == Id.PLAYING || state == Id.PAUSED
        fun minNumPeriods(): Int = when {
            inPeriod() || state == Id.SUMMARY || state == Id.SAVE_MENU -> period
            state == Id.HALFTIME -> period + 1
            else -> 1
        }

        private fun setLapFields() {
            calls.add("setLapFields")
            lapPeriod = period
            val ms = stoppageMs()
            val s = if (ms <= 0) 0 else ms / 1000
            lapStop = (if (s > 65535) 65535 else s).toInt()
        }
        private fun pushSession() {
            calls.add("setSessionFields")
            sHalf = halfLen
            sNum = numPeriods
            sPos = position
            sHome = if (hasScore) home else null
            sAway = if (hasScore) away else null
        }
        private fun closeLap() {
            closedLaps.add(lapPeriod to lapStop)
        }
        private fun gpsEnable() {
            gpsEn++
            gpsOn = true
        }
        private fun gpsDisable() {
            gpsDis++
            gpsOn = false
        }
        private fun reset() {
            state = Id.PRE_MATCH
            period = 0
            endReason = null
            lockedOn = false
            htStart = null
            htHeld = 0
            alertFired = false
            clkReset()
            hasScore = false
            home = 0
            away = 0
            goals.clear()
            sessionsEnded++
        }

        fun button(createFails: Boolean) {
            when (state) {
                Id.PRE_MATCH -> {
                    calls.add("create")
                    if (createFails) {
                        startFailed = true
                        return
                    }
                    startFailed = false
                    hasScore = scoreSetting
                    home = 0
                    away = 0
                    goals.clear()
                    endReason = null
                    lockedOn = false
                    htStart = null
                    htHeld = 0
                    pushSession()
                    calls.add("start")
                    period = 1
                    clkReset()
                    clkStart()
                    alertFired = false
                    gpsEnable()
                    state = Id.PLAYING
                    kickoffs++
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    setLapFields()
                    calls.add("addLap")
                    closeLap()
                    period += 1
                    clkReset()
                    clkStart()
                    alertFired = false
                    htStart = null
                    gpsEnable()
                    state = Id.PLAYING
                }
                Id.SUMMARY -> state = Id.SAVE_MENU
                else -> {}
            }
        }

        fun resumeTap() {
            if (state == Id.PAUSED && !lockedOn) state = Id.PLAYING
        }

        fun stopTap() {
            if (state == Id.PAUSED && !lockedOn) {
                endReason = EndReason.STOPPED
                lockedOn = false
                calls.add("stop")
                state = Id.SUMMARY
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endHalf() {
            if (!inPeriod()) return
            if (period < numPeriods) {
                setLapFields()
                clkStop()
                gpsDisable()
                htStart = time.nowMs()
                state = Id.HALFTIME
                halftimes++
            } else {
                clkStop()
                setLapFields()
                endReason = EndReason.FINISHED
                lockedOn = false
                calls.add("stop")
                state = Id.SUMMARY
                finishes++
            }
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                htHeld = halftimeMs()
                htStart = null
                endReason = EndReason.ENDED_AT_HALFTIME
                lockedOn = false
                calls.add("stop")
                state = Id.SUMMARY
            }
        }

        fun resumeChosen() {
            if (state != Id.SAVE_MENU) return
            if (endReason == EndReason.ENDED_AT_HALFTIME) {
                htStart = time.nowMs() - htHeld
                htHeld = 0
                endReason = null
                if (numPeriods <= period) {
                    numPeriods = period + 1
                    pushSession()
                }
                calls.add("start")
                state = Id.HALFTIME
                return
            }
            if (endReason == EndReason.FINISHED) clkStart()
            calls.add("start")
            endReason = null
            state = Id.PLAYING
        }

        fun save(fails: Boolean): Boolean {
            if (state != Id.SAVE_MENU) return false
            setLapFields()
            pushSession()
            calls.add("save")
            if (fails) return false
            closeLap()
            gpsDisable()
            reset()
            return true
        }

        fun discard(fails: Boolean): Boolean {
            if (state != Id.SAVE_MENU) return false
            calls.add("discard")
            if (fails) return false
            gpsDisable()
            reset()
            return true
        }

        fun tick() {
            if (clkRun && !alertFired && clock() >= halfLen * 60000L) {
                alertFired = true
                alerts++
            }
        }

        fun setLocked(on: Boolean) {
            if (!on) {
                lockedOn = false
            } else if (inPeriod() || state == Id.HALFTIME) {
                lockedOn = true
            }
        }

        fun goal(h: Boolean) {
            if (!hasScore || lockedOn || !inPeriod()) return
            if (h) home++ else away++
            goals.add(h)
            goalTicks++
            pushSession()
        }

        fun undoGoal(): Boolean {
            val n = goals.size
            if (!hasScore || !inPeriod() || n == 0) return false
            if (goals[n - 1]) home-- else away--
            goals.removeAt(n - 1)
            pushSession()
            return true
        }

        fun applyHalfLength(v: Int): Boolean {
            if (v < 1 || v > 60) return false
            halfLen = v
            if (halfLen * 60000L > clock()) alertFired = false
            if (etLen > halfLen) etLen = halfLen
            if (inSession()) pushSession()
            return true
        }

        fun applyEtLength(v: Int): Boolean {
            if (v < 1 || v > halfLen) return false
            etLen = v
            return true
        }

        fun applyNumPeriods(v: Int): Boolean {
            var lo = minNumPeriods()
            if (lo < 1) lo = 1
            if (v < lo || v > 4) return false
            numPeriods = v
            if (inSession()) pushSession()
            return true
        }

        fun applyPosition(v: Int): Boolean {
            if (v < 0 || v > 4) return false
            position = v
            if (inSession()) pushSession()
            return true
        }

        fun appExit() {
            if (inSession()) {
                setLapFields()
                pushSession()
                calls.add("stop")
                calls.add("save")
                closeLap()
                reset()
            }
            gpsDisable()
        }
    }

    private fun check(r: Rig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state || c.getPeriod() != m.period || c.endReason() != m.endReason) {
            return "state/period/endReason ${c.getState()}/${c.getPeriod()}/${c.endReason()} != model ${m.state}/${m.period}/${m.endReason}"
        }
        if (c.isLocked() != m.lockedOn || c.startFailed() != m.startFailed) return "lock/startFailed"
        if (c.clockMs() != m.clock() || c.stoppageMs() != m.stoppageMs()) {
            return "clock/stoppage ${c.clockMs()}/${c.stoppageMs()} != model ${m.clock()}/${m.stoppageMs()}"
        }
        if (c.halftimeMs() != m.halftimeMs()) return "halftimeMs ${c.halftimeMs()} != model ${m.halftimeMs()}"
        if (c.periodLengthMin() != m.halfLen || c.numPeriods() != m.numPeriods || c.minNumPeriods() != m.minNumPeriods()) {
            return "periodLength/numPeriods/min ${c.periodLengthMin()}/${c.numPeriods()}/${c.minNumPeriods()} != model ${m.halfLen}/${m.numPeriods}/${m.minNumPeriods()}"
        }
        if (c.isLastPeriod() != (m.inSession() && m.period >= m.numPeriods) ||
            c.endHalfDue() != (m.state == Id.PLAYING && m.clock() >= m.halfLen * 60000L)
        ) return "isLastPeriod/endHalfDue ${c.isLastPeriod()}/${c.endHalfDue()}"
        if (c.scoreEnabled() != m.hasScore || c.homeScore() != (if (m.hasScore) m.home else null) ||
            c.awayScore() != (if (m.hasScore) m.away else null)
        ) return "score ${c.scoreEnabled()} ${c.homeScore()}-${c.awayScore()} != model ${m.hasScore} ${m.home}-${m.away}"
        val alr = r.r.alr
        if (alr.endOfHalfCount != m.alerts || c.alertCount() != m.alerts || alr.goalTickCount != m.goalTicks) {
            return "alerts/goalTicks ${alr.endOfHalfCount}/${alr.goalTickCount} != model ${m.alerts}/${m.goalTicks}"
        }
        if (alr.shootoutDecidedCount != 0 || c.decidedCount() != 0 || c.etPlayed() || c.shootout() != null || c.offersExtraTime()) {
            return "knockout read model not idle"
        }
        val s = r.r.settings
        if (s.knockout() || s.halfLength() != m.halfLen || s.etLength() != m.etLen || s.position() != m.position ||
            s.scoreEnabled() != m.scoreSetting || s.clockDown() != m.clockDown
        ) return "settings differ (knockout ${s.knockout()}, et ${s.etLength()} vs ${m.etLen})"
        val g = r.r.gps
        if (g.enabled != m.gpsOn || g.enableCalls != m.gpsEn || g.disableCalls != m.gpsDis) {
            return "GPS ${g.enabled} ${g.enableCalls}/${g.disableCalls} != model ${m.gpsOn} ${m.gpsEn}/${m.gpsDis}"
        }
        val lifecycle = m.calls.filterNot { it.startsWith("set") }
        if (r.r.rec.calls != lifecycle) return "recorder log ${r.r.rec.calls} != model $lifecycle"
        val f = r.r.rec.facts
        val session = listOf(f?.halfLen, f?.numPeriods, f?.position, f?.home, f?.away)
        val mSession = listOf(m.sHalf, m.sNum, m.sPos, m.sHome, m.sAway)
        if (session != mSession) return "session facts $session != model $mSession"
        if (f?.etLen != null || f?.penHome != null || f?.penAway != null) return "knockout facts written: $f"
        val rl = r.r.rec.factsAtLapClose
        if (rl.size != m.closedLaps.size) return "closed laps ${rl.size} != model ${m.closedLaps.size}"
        for (j in r.lapIdx until rl.size) {
            val got = rl[j]?.period to rl[j]?.stoppageSec
            if (got != m.closedLaps[j]) return "closed lap $j: $got != model ${m.closedLaps[j]}"
        }
        r.lapIdx = rl.size
        return null
    }

    private fun doOp(op: Int, rng: Prng, r: Rig, m: Model, allowFail: Boolean): String? {
        val c = r.ctl
        val rec = r.r.rec
        r.op = op
        r.arg = null
        when (op) {
            OP_BUTTON -> {
                val kickoff = m.state == Id.PRE_MATCH
                val cf = allowFail && kickoff && rng.intIn(0, 5) == 0
                r.arg = cf
                rec.failCreate = cf
                c.onButton()
                rec.failCreate = false
                m.button(cf)
                if (kickoff && !cf) {
                    val spec = rec.createdFields
                    if (spec == null || spec.knockoutFields || spec.scoreFields != m.hasScore) {
                        return "kickoff FieldSpec wrong (knockoutFields must be false)"
                    }
                }
            }
            OP_RESUME_TAP -> { c.onResumeTapped(); m.resumeTap() }
            OP_STOP_TAP -> { c.onStopTapped(); m.stopTap() }
            OP_END_HALF -> { c.onEndHalfConfirmed(); m.endHalf() }
            OP_END_MATCH -> { c.onEndMatchConfirmed(); m.endMatch() }
            OP_SUMMARY_DONE -> { c.onSummaryDone(); m.summaryDone() }
            OP_RESUME -> { c.onResumeChosen(); m.resumeChosen() }
            OP_SAVE -> {
                val sf = allowFail && rng.intIn(0, 3) == 0
                r.arg = sf
                rec.failSave = sf
                val got = c.onSaveChosen()
                rec.failSave = false
                if (got != m.save(sf)) return "onSaveChosen returned $got"
            }
            OP_DISCARD -> {
                val df = allowFail && rng.intIn(0, 3) == 0
                r.arg = df
                rec.failDiscard = df
                val got = c.onDiscardConfirmed()
                rec.failDiscard = false
                if (got != m.discard(df)) return "onDiscardConfirmed returned $got"
            }
            OP_GOAL -> {
                val h = rng.bool()
                r.arg = h
                c.onGoal(h)
                m.goal(h)
            }
            OP_UNDO -> {
                val got = c.onUndoGoal()
                if (got != m.undoGoal()) return "onUndoGoal returned $got"
            }
            OP_LOCK -> {
                val on = rng.intIn(0, 2) != 0
                r.arg = on
                c.setLocked(on)
                m.setLocked(on)
            }
            OP_HALF_LEN -> {
                val hl = rng.intIn(0, 61)
                r.arg = hl
                if (c.applyHalfLength(hl) != m.applyHalfLength(hl)) return "applyHalfLength result differs"
            }
            OP_ET_LEN -> {
                val el = rng.intIn(-1, m.halfLen + 2)
                r.arg = el
                if (c.applyEtLength(el) != m.applyEtLength(el)) return "applyEtLength result differs"
            }
            OP_NUM_PERIODS -> {
                val np = rng.intIn(0, 5)
                r.arg = np
                if (c.applyNumPeriods(np) != m.applyNumPeriods(np)) return "applyNumPeriods result differs"
            }
            OP_POSITION -> {
                val pos = rng.intIn(-1, 5)
                r.arg = pos
                if (c.applyPosition(pos) != m.applyPosition(pos)) return "applyPosition result differs"
            }
            OP_SCORE_ON -> {
                val so = rng.bool()
                r.arg = so
                if (!c.applyScoreEnabled(so)) return "applyScoreEnabled rejected"
                m.scoreSetting = so
            }
            OP_CLOCK_DOWN -> {
                val cd = rng.bool()
                r.arg = cd
                if (!c.applyClockDown(cd)) return "applyClockDown rejected"
                m.clockDown = cd
            }
            OP_TICK -> { c.tick(); m.tick() }
            OP_OVERRUN -> {
                var over = m.halfLen * 60000L - m.clock() + rng.intIn(0, 5 * 60000)
                if (over < 0) over = rng.intIn(0, 60000).toLong()
                r.arg = over
                r.r.time.advance(over)
                c.tick()
                m.tick()
            }
            OP_EXIT -> { c.onAppExit(); m.appExit() }
            // FULL_TIME / SHOOTOUT intents are unreachable with Knockout off: no-ops.
            OP_EXTRA_TIME -> c.onExtraTimeChosen()
            OP_PENALTIES -> c.onPenaltiesChosen()
            OP_KICK -> c.onKick(rng.bool(), rng.bool())
            OP_UNDO_KICK -> if (c.onUndoKick()) return "onUndoKick returned true"
            OP_END_SHOOTOUT -> c.onEndShootoutConfirmed()
            OP_FT_END_MATCH -> c.onFullTimeEndMatch()
            else -> {
                val ms = (if (rng.intIn(0, 3) == 0) rng.intIn(0, 1000) else rng.intIn(0, 8 * 60000)).toLong()
                r.arg = ms
                r.r.time.advance(ms)
                if (rng.bool()) {
                    c.tick()
                    m.tick()
                }
            }
        }
        return null
    }

    private fun randomOp(rng: Prng): Int {
        val k = rng.intIn(0, 63)
        return when {
            k < 7 -> OP_BUTTON
            k < 9 -> OP_RESUME_TAP
            k < 10 -> OP_STOP_TAP
            k < 15 -> OP_END_HALF
            k < 17 -> OP_END_MATCH
            k < 18 -> OP_SUMMARY_DONE
            k < 20 -> OP_RESUME
            k < 22 -> OP_SAVE
            k < 23 -> OP_DISCARD
            k < 26 -> OP_GOAL
            k < 27 -> OP_UNDO
            k < 29 -> OP_LOCK
            k < 30 -> OP_HALF_LEN
            k < 32 -> OP_ET_LEN
            k < 33 -> OP_NUM_PERIODS
            k < 34 -> OP_POSITION
            k < 35 -> OP_SCORE_ON
            k < 36 -> OP_CLOCK_DOWN
            k < 38 -> OP_TICK
            k < 43 -> OP_OVERRUN
            k < 44 -> if (rng.intIn(0, 2) == 0) OP_EXIT else OP_TICK
            k < 50 -> OP_EXTRA_TIME + (k - 44)
            else -> OP_ADVANCE
        }
    }

    private fun finalOp(m: Model, mode: Int): Int {
        if (mode == 0) return OP_EXIT
        return when (m.state) {
            Id.PLAYING, Id.PAUSED -> OP_END_HALF
            Id.HALFTIME -> OP_END_MATCH
            Id.SUMMARY -> OP_SUMMARY_DONE
            else -> if (mode == 1) OP_SAVE else OP_DISCARD
        }
    }

    @Test
    fun knockoutOffPreservation() {
        var kickoffs = 0
        var halftimes = 0
        var finishes = 0
        var ended = 0
        var alerts = 0
        for (it in 0 until ITERATIONS) {
            val seed = SEED + it
            val rng = Prng(seed)
            val r = Rig(rng.intIn(0, 1000000).toLong())
            val m = Model(r.r.time)
            fun bad(step: Int, msg: String): Nothing =
                fail("Property 9 failed: seed $seed, step $step (${NAMES.getOrElse(r.op) { "op${r.op}" }}${r.arg?.let { " $it" } ?: ""}): $msg")
            if (r.r.settings.knockout()) bad(0, "Knockout is on at start")
            (doOp(OP_BUTTON, rng, r, m, false) ?: check(r, m))?.let { bad(0, it) }
            var step = 1
            while (step <= RANDOM_STEPS) {
                (doOp(randomOp(rng), rng, r, m, true) ?: check(r, m))?.let { e -> bad(step, e) }
                step++
            }
            val mode = rng.intIn(0, 2)
            var f = 0
            while (f < FINAL_STEPS && m.state != Id.PRE_MATCH) {
                (doOp(finalOp(m, mode), rng, r, m, false) ?: check(r, m))?.let { e -> bad(step + f, e) }
                f++
            }
            if (m.state != Id.PRE_MATCH) bad(step + FINAL_STEPS, "Match did not end (state ${m.state})")
            if (r.r.rec.facts?.etLen != null) bad(step + FINAL_STEPS, "knockout facts written")
            kickoffs += m.kickoffs
            halftimes += m.halftimes
            finishes += m.finishes
            ended += m.sessionsEnded
            alerts += m.alerts
        }
        assertTrue(
            kickoffs > 0 && halftimes > 0 && finishes > 0 && alerts > 0 && ended >= ITERATIONS,
            "Property 9: vacuous run (kickoffs $kickoffs, halftimes $halftimes, finishes $finishes, alerts $alerts, ended $ended)",
        )
    }
}
