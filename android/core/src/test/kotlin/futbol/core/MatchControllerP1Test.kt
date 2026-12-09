package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP1Test.mc.
// Feature: futbol-activity-tracker, Property 1: State machine validity
//
// For any sequence of intents applied from PreMatch, the controller's state after each step is
// the target given by the state diagram if the intent is allowed; otherwise state, period,
// clock and recorder calls are unchanged. An independent reference model (state, Period,
// endReason, Match Clock, lock, Number of Periods, and with Knockout on Extra time and the
// Shootout's Kicks) is checked after every step. About a third of the seeds turn Knockout on
// and also draw Full-Time Decision / Shootout intents from Prng(seed + KO_OFFSET).
// Same seeds and op tables as the Garmin test. The Garmin "states visited" debug log is not ported.
// **Validates: Requirements 1.2, 2.1, 2.6, 2.7, 4.4, 4.7, 4.8, 6.1, 6.4, 6.10, 7.1, 7.7, 7.8;
// 2.8, 11.3 (extra-time-and-penalties)**
class MatchControllerP1Test {
    private class Rig {
        val r = ControllerRig()
        val time = r.time
        val rec = r.rec
        val settings = r.settings
        val ctl = r.ctl

        var rState = Id.PRE_MATCH
        var rPeriod = 0
        var rEnd: EndReason? = null
        var rLocked = false
        var rNumPeriods = 2
        var rClockAcc = 0L
        var rClockRunning = false
        var rClockStart = 0L
        var rKnockout = false
        var rEtPlayed = false
        var rKicks: MutableList<Boolean>? = null

        fun rClock(): Long = rClockAcc + (if (rClockRunning) time.nowMs() - rClockStart else 0L)

        fun rClockReset() {
            rClockAcc = 0
            rClockRunning = false
        }

        fun rClockStartRun() {
            if (!rClockRunning) {
                rClockRunning = true
                rClockStart = time.nowMs()
            }
        }

        fun rClockStop() {
            if (rClockRunning) {
                rClockAcc += time.nowMs() - rClockStart
                rClockRunning = false
            }
        }

        fun rInPeriod(): Boolean = rState == Id.PLAYING || rState == Id.PAUSED

        fun rToPreMatch() {
            rState = Id.PRE_MATCH
            rPeriod = 0
            rEnd = null
            rLocked = false
            rClockReset()
            rEtPlayed = false
            rKicks = null
        }

        fun rToSummary(reason: EndReason) {
            rState = Id.SUMMARY
            rEnd = reason
            rLocked = false
        }

        fun rNumPeriodsFrozen(): Boolean = rEtPlayed || rState == Id.FULL_TIME || rState == Id.SHOOTOUT

        fun rMinNumPeriods(): Int {
            if (rInPeriod() || rState == Id.SUMMARY || rState == Id.SAVE_MENU ||
                rState == Id.FULL_TIME || rState == Id.SHOOTOUT
            ) return rPeriod
            if (rState == Id.HALFTIME) return rPeriod + 1
            return 1
        }

        fun rButton(): Boolean {
            when (rState) {
                Id.PRE_MATCH -> {
                    if (!rec.failCreate) {
                        rState = Id.PLAYING
                        rPeriod = 1
                        rEnd = null
                        rLocked = false
                        rClockReset()
                        rClockStartRun()
                        rEtPlayed = false
                        rKicks = null
                    }
                    return true
                }
                Id.PLAYING -> { rState = Id.PAUSED; return true }
                Id.PAUSED -> { rState = Id.PLAYING; return true }
                Id.HALFTIME -> {
                    rState = Id.PLAYING
                    rPeriod += 1
                    rClockReset()
                    rClockStartRun()
                    return true
                }
                Id.SUMMARY -> { rState = Id.SAVE_MENU; return true }
                else -> return false
            }
        }

        fun rResumeTap(): Boolean {
            if (rState != Id.PAUSED || rLocked) return false
            rState = Id.PLAYING
            return true
        }

        fun rStopTap(): Boolean {
            if (rState != Id.PAUSED || rLocked) return false
            rToSummary(EndReason.STOPPED)
            return true
        }

        fun rEndHalf(): Boolean {
            if (!rInPeriod()) return false
            rClockStop()
            if (rPeriod == rNumPeriods + 2 || (rPeriod == rNumPeriods && rKnockout)) {
                rState = Id.FULL_TIME
            } else if (rPeriod < rNumPeriods || rPeriod == rNumPeriods + 1) {
                rState = Id.HALFTIME
            } else {
                rToSummary(EndReason.FINISHED)
            }
            return true
        }

        fun rExtraTime(): Boolean {
            if (rState != Id.FULL_TIME || rPeriod != rNumPeriods) return false
            rState = Id.HALFTIME
            rEtPlayed = true
            return true
        }

        fun rPenalties(): Boolean {
            if (rState != Id.FULL_TIME) return false
            rState = Id.SHOOTOUT
            rKicks = mutableListOf()
            return true
        }

        fun rFullTimeEndMatch(): Boolean {
            if (rState != Id.FULL_TIME) return false
            rToSummary(EndReason.FINISHED)
            return true
        }

        fun rKick(home: Boolean): Boolean {
            val ks = rKicks
            if (rState != Id.SHOOTOUT || rLocked || ks == null) return false
            if (ks.count { it == home } >= 30) return false
            ks.add(home)
            return true
        }

        fun rUndoKick(): Boolean {
            val ks = rKicks
            if (rState != Id.SHOOTOUT || ks == null || ks.isEmpty()) return false
            ks.removeAt(ks.size - 1)
            return true
        }

        fun rEndShootout(): Boolean {
            if (rState != Id.SHOOTOUT) return false
            rToSummary(EndReason.ENDED_AT_SHOOTOUT)
            return true
        }

        fun rSummaryDone(): Boolean {
            if (rState != Id.SUMMARY) return false
            rState = Id.SAVE_MENU
            return true
        }

        fun rSaveOrDiscard(fails: Boolean): Boolean {
            if (rState != Id.SAVE_MENU) return false
            if (!fails) rToPreMatch()
            return true
        }

        fun rEndMatch(): Boolean {
            if (rState == Id.FULL_TIME) return rFullTimeEndMatch()
            if (rState != Id.HALFTIME) return false
            rToSummary(EndReason.ENDED_AT_HALFTIME)
            return true
        }

        fun rResumeChosen(): Boolean {
            if (rState != Id.SAVE_MENU) return false
            if (rEnd == EndReason.ENDED_AT_HALFTIME) {
                rState = Id.HALFTIME
                rEnd = null
                if (!rEtPlayed && rNumPeriods <= rPeriod) rNumPeriods = rPeriod + 1
                return true
            }
            if (rEnd == EndReason.ENDED_AT_SHOOTOUT) {
                rState = Id.SHOOTOUT
                rEnd = null
                return true
            }
            if (rEnd == EndReason.FINISHED) rClockStartRun()
            rState = Id.PLAYING
            rEnd = null
            return true
        }

        fun rGoal(): Boolean = rInPeriod() && !rLocked

        fun rUndo(): Boolean = rInPeriod()

        fun rSetLocked(on: Boolean) {
            if (on && !(rInPeriod() || rState == Id.HALFTIME || rState == Id.SHOOTOUT)) return
            rLocked = on
        }

        fun rAppExit() {
            if (rState != Id.PRE_MATCH) rToPreMatch()
        }
    }

    private companion object {
        const val STEPS = 30
        const val SEED_BASE = 1000
        const val OP_COUNT = 24
        const val KO_OFFSET = 500000
        val KO_NAMES = listOf("extraTime", "penalties", "kick", "kick", "kick", "undoKick", "endShootout",
            "fullTimeEndMatch")
        val NAMES = listOf("button", "button", "button", "button", "resumeTap", "stopTap", "endHalf", "endHalf",
            "summaryDone", "save", "discard", "resumeChosen", "goal", "undo", "tick", "advance", "advance",
            "lockOn", "lockOff", "numPeriods", "halfLength", "scoreEnabled", "appExit", "endMatch")
    }

    private fun runRange(from: Int, to: Int) {
        for (s in from until to) runSeed(SEED_BASE + s, STEPS)
    }

    private fun runSeed(seed: Int, steps: Int) {
        val p = Prng(seed)
        val r = Rig()
        val ko = Prng(seed + KO_OFFSET)
        r.rKnockout = ko.intIn(0, 2) == 0
        if (r.rKnockout) r.ctl.applyKnockout(true)
        for (step in 0 until steps) {
            if (r.rKnockout && ko.intIn(0, 2) == 0) {
                stepKo(r, ko)?.let { fail("P1 seed=$seed step=$step (Knockout): $it") }
            }
            r.rec.failCreate = p.intIn(0, 5) == 0
            r.rec.failSave = p.intIn(0, 3) == 0
            r.rec.failDiscard = p.intIn(0, 3) == 0
            val op = p.intIn(0, OP_COUNT - 1)
            val arg = p.intIn(0, 61)
            val flag = p.bool()
            step1(r, op, arg, flag, p)?.let {
                fail("P1 seed=$seed step=$step op=${NAMES[op]} arg=$arg flag=$flag: $it")
            }
        }
    }

    private fun step1(r: Rig, op: Int, arg: Int, flag: Boolean, p: Prng): String? {
        val c = r.ctl
        val before = snap(r)
        var acted = true
        var intent = true
        var err: String? = null
        when {
            op <= 3 -> { acted = r.rButton(); c.onButton() }
            op == 4 -> { acted = r.rResumeTap(); c.onResumeTapped() }
            op == 5 -> { acted = r.rStopTap(); c.onStopTapped() }
            op <= 7 -> { acted = r.rEndHalf(); c.onEndHalfConfirmed() }
            op == 8 -> { acted = r.rSummaryDone(); c.onSummaryDone() }
            op == 9 -> {
                val willFail = r.rec.failSave
                acted = r.rSaveOrDiscard(willFail)
                val res = c.onSaveChosen()
                if (res != (acted && !willFail)) err = "onSaveChosen returned $res"
            }
            op == 10 -> {
                val willFail = r.rec.failDiscard
                acted = r.rSaveOrDiscard(willFail)
                val res = c.onDiscardConfirmed()
                if (res != (acted && !willFail)) err = "onDiscardConfirmed returned $res"
            }
            op == 11 -> { acted = r.rResumeChosen(); c.onResumeChosen() }
            op == 12 -> { acted = r.rGoal(); c.onGoal(flag) }
            op == 13 -> { acted = r.rUndo(); c.onUndoGoal() }
            op == 23 -> { acted = r.rEndMatch(); c.onEndMatchConfirmed() }
            else -> {
                intent = false
                if (op == 14) {
                    c.tick()
                } else if (op <= 16) {
                    r.time.advance(arg * 10000L)
                } else if (op == 17) {
                    r.rSetLocked(true)
                    c.setLocked(true)
                } else if (op == 18) {
                    r.rSetLocked(false)
                    c.setLocked(false)
                } else if (op == 19) {
                    val v = arg % 6
                    val expect = v >= 1 && v <= 4 && v >= r.rMinNumPeriods() && !r.rNumPeriodsFrozen()
                    val res = c.applyNumPeriods(v)
                    if (res != expect) err = "applyNumPeriods($v) returned $res, min ${r.rMinNumPeriods()}"
                    if (expect) r.rNumPeriods = v
                } else if (op == 20) {
                    c.applyHalfLength(arg)
                } else if (op == 21) {
                    c.applyScoreEnabled(flag)
                } else if (op == 22 && p.intIn(0, 2) == 0) {
                    r.rAppExit()
                    c.onAppExit()
                }
            }
        }
        if (err != null) return err
        compare(r)?.let { return it }
        if (intent && !acted) {
            val after = snap(r)
            val names = listOf("state", "period", "clock", "recorder calls")
            for (i in before.indices) {
                if (before[i] != after[i]) return "no-op changed ${names[i]}: ${before[i]} -> ${after[i]}"
            }
        }
        return null
    }

    private fun snap(r: Rig): List<Any> =
        listOf(r.ctl.getState(), r.ctl.getPeriod(), r.ctl.clockMs(), r.rec.calls.size)

    private fun compare(r: Rig): String? {
        val c = r.ctl
        if (c.getState() != r.rState) return "state ${c.getState()}, expected ${r.rState}"
        if (c.getPeriod() != r.rPeriod) return "period ${c.getPeriod()}, expected ${r.rPeriod}"
        if (c.endReason() != r.rEnd) return "endReason ${c.endReason()}, expected ${r.rEnd}"
        if (c.clockMs() != r.rClock()) return "clock ${c.clockMs()}, expected ${r.rClock()}"
        if (c.isLocked() != r.rLocked) return "locked ${c.isLocked()}, expected ${r.rLocked}"
        if (r.settings.numPeriods() != r.rNumPeriods) {
            return "numPeriods ${r.settings.numPeriods()}, expected ${r.rNumPeriods}"
        }
        val lenMin = if (r.rPeriod > r.rNumPeriods) r.settings.etLength() else r.settings.halfLength()
        val due = r.rState == Id.PLAYING && r.rClock() >= lenMin * 60000L
        if (c.endHalfDue() != due) return "endHalfDue ${c.endHalfDue()}, expected $due"
        if (r.rKnockout) {
            if (c.etPlayed() != r.rEtPlayed) return "etPlayed ${c.etPlayed()}, expected ${r.rEtPlayed}"
            val sh = c.shootout()
            val ks = r.rKicks
            if ((sh == null) != (ks == null)) return "shootout $sh, expected $ks"
            if (sh != null && ks != null) {
                val kh = ks.count { it }
                if (sh.kicks(true) != kh || sh.kicks(false) != ks.size - kh) {
                    return "Kicks ${sh.kicks(true)}/${sh.kicks(false)}, expected $kh/${ks.size - kh}"
                }
            }
        }
        return null
    }

    private fun stepKo(r: Rig, ko: Prng): String? {
        val c = r.ctl
        val before = snap(r)
        var acted: Boolean
        val op = ko.intIn(0, 7)
        var err: String? = null
        when {
            op == 0 -> { acted = r.rExtraTime(); c.onExtraTimeChosen() }
            op == 1 -> { acted = r.rPenalties(); c.onPenaltiesChosen() }
            op <= 4 -> {
                val home = ko.bool()
                acted = r.rKick(home)
                c.onKick(home, ko.bool())
            }
            op == 5 -> {
                acted = r.rUndoKick()
                val res = c.onUndoKick()
                if (res != acted) err = "onUndoKick returned $res"
            }
            op == 6 -> { acted = r.rEndShootout(); c.onEndShootoutConfirmed() }
            else -> { acted = r.rFullTimeEndMatch(); c.onFullTimeEndMatch() }
        }
        if (err == null) err = compare(r)
        if (err == null && !acted) {
            val after = snap(r)
            for (i in before.indices) {
                if (before[i] != after[i]) {
                    err = "no-op changed snapshot field $i: ${before[i]} -> ${after[i]}"
                    break
                }
            }
        }
        return err?.let { "ko op ${KO_NAMES[op]}: $it" }
    }

    @Test
    fun stateMachineSeeds0to24() = runRange(0, 25)

    @Test
    fun stateMachineSeeds25to49() = runRange(25, 50)

    @Test
    fun stateMachineSeeds50to74() = runRange(50, 75)

    @Test
    fun stateMachineSeeds75to99() = runRange(75, 100)
}
