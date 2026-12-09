package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

// Port of garmin/test/MatchControllerElapsedPropertyTest.mc.
// Feature: match-clock-and-labels-fix, Property 6: Elapsed frozen after Stop (C6)
// Feature: match-clock-and-labels-fix, Property 7: Elapsed for other end reasons and states
// **Validates: Requirements 2.8, 3.3, 3.4, 3.8**
//
// Property 6: for any Match reaching Paused through a random prefix, after onStopTapped()
// summaryElapsedMs() equals the elapsed time read at the Stop through ticks and onSummaryDone();
// after Resume it equals the live snapshot again. Property 7: elapsed stays frozen after every
// other end reason; Resume continues the clock / halftime timer; the recorder log equals the
// reference. About a third of the iterations turn Knockout on (separate Prng(seed + KO_OFFSET)).
//
// Re-expressed: the reference log keeps the Garmin names, and the field calls
// (setLapFields, setSessionFields, setKnockoutFields) are filtered out before comparing with
// the Kotlin lifecycle log. Iterations raised from 60 to 100 (Property 6) and from 2 x 30 to
// 100 (Property 7, one test).
class MatchControllerElapsedPropertyTest {
    private companion object {
        const val P6_ITERATIONS = 100
        const val P6_PREFIX_STEPS = 12
        const val P6_AFTER_STEPS = 10
        const val P6_SEED = 24000
        const val KO_OFFSET = 500000

        const val P7_ITERATIONS = 100
        const val P7_PREFIX_STEPS = 10
        const val P7_AFTER_STEPS = 8
        const val P7_SEED = 34000
        const val K_FINISHED = 0
        const val K_ENDED_AT_HALFTIME = 1
        const val K_STOPPED = 2
        const val K_ENDED_AT_SHOOTOUT = 3
    }

    private class ElRig(numPeriods: Int, halfLen: Int) {
        val r = ControllerRig()
        val ctl get() = r.ctl
        val rec get() = r.rec

        init {
            ctl.applyNumPeriods(numPeriods)
            ctl.applyHalfLength(halfLen)
        }

        fun pass(ms: Long) {
            r.time.advance(ms)
            ctl.tick()
        }
    }

    // ---- Property 6 -----------------------------------------------------------

    private fun toPaused(rng: Prng, r: ElRig, ko: Boolean, errs: MutableList<String>): String {
        val log = StringBuilder("kickoff")
        r.ctl.onButton()
        for (i in 0 until P6_PREFIX_STEPS) {
            val k = rng.intIn(0, 3)
            if (k == 0) {
                val ms = rng.intIn(0, 120000)
                r.pass(ms.toLong())
                log.append(" w$ms")
            } else if (k == 1) {
                r.ctl.onButton()
                r.pass(rng.intIn(0, 30000).toLong())
                r.ctl.onButton()
                log.append(" pause/resume")
            } else if (k == 2) {
                r.ctl.onGoal(rng.bool())
                log.append(" goal")
            } else if (r.ctl.getPeriod() < r.ctl.numPeriods() || (ko && r.ctl.getPeriod() == r.ctl.numPeriods() + 1)) {
                r.ctl.onEndHalfConfirmed()
                r.pass(rng.intIn(0, 60000).toLong())
                r.ctl.onButton()
                log.append(" endHalf/kickoff")
            } else if (ko) {
                log.append(fullTime(rng, r, errs))
            }
        }
        if (r.ctl.getState() == Id.PLAYING) r.ctl.onButton()
        val pw = rng.intIn(0, 30000)
        r.pass(pw.toLong())
        log.append(" pause w$pw")
        return log.toString()
    }

    private fun fullTime(rng: Prng, r: ElRig, errs: MutableList<String>): String {
        val p = r.ctl.getPeriod()
        val n = r.ctl.numPeriods()
        r.ctl.onEndHalfConfirmed()
        if (r.ctl.getState() != Id.FULL_TIME || r.ctl.getPeriod() != p) {
            errs.add("End half at p $p (n $n) gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected FULL_TIME")
            return " endHalf/BAD"
        }
        r.pass(rng.intIn(0, 60000).toLong())
        if (p == n && rng.bool()) {
            r.ctl.onExtraTimeChosen()
            if (r.ctl.getState() != Id.HALFTIME || r.ctl.getPeriod() != p) {
                errs.add("Extra time gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected HALFTIME p $p")
                return " endHalf/fullTime/et/BAD"
            }
            r.pass(rng.intIn(0, 60000).toLong())
            r.ctl.onButton()
            if (r.ctl.getState() != Id.PLAYING || r.ctl.getPeriod() != p + 1) {
                errs.add("ET kickoff gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected PLAYING p ${p + 1}")
            }
            return " endHalf/fullTime/et/kickoff"
        }
        r.ctl.onEndMatchConfirmed()
        if (r.ctl.getState() != Id.SUMMARY || r.ctl.endReason() != EndReason.FINISHED) {
            errs.add("End match in FULL_TIME gave state ${r.ctl.getState()} reason ${r.ctl.endReason()}")
            return " endHalf/fullTime/endMatch/BAD"
        }
        r.ctl.onSummaryDone()
        r.ctl.onResumeChosen()
        if (r.ctl.getState() != Id.PLAYING || r.ctl.getPeriod() != p) {
            errs.add("Resume after FULL_TIME End match gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected PLAYING p $p")
        }
        return " endHalf/fullTime/endMatch/resume"
    }

    @Test
    fun elapsedFrozenAfterStopConcrete() {
        val r = ElRig(2, 45)
        r.ctl.onButton()
        r.pass(1864000) // 31:04
        r.ctl.onButton()
        r.ctl.onStopTapped()
        val atStop = r.rec.elapsedMs()
        r.pass(20000)
        assertEquals(Id.SUMMARY, r.ctl.getState())
        assertEquals(atStop, r.ctl.summaryElapsedMs(), "Property 6: Stop at $atStop ms, 20 s later")
    }

    @Test
    fun elapsedFrozenAfterStopProperty() {
        var ftIters = 0
        for (it in 0 until P6_ITERATIONS) {
            val seed = P6_SEED + it
            val rng = Prng(seed)
            val r = ElRig(rng.intIn(2, 4), rng.intIn(1, 5))
            val ko = Prng(seed + KO_OFFSET).intIn(0, 2) == 0
            if (ko) r.ctl.applyKnockout(true)
            val errs = mutableListOf<String>()
            var log = (if (ko) "ko " else "") + toPaused(rng, r, ko, errs)
            if (errs.isNotEmpty()) fail("Property 6 failed: seed $seed [$log]: ${errs[0]}")
            if (r.ctl.getState() != Id.PAUSED) fail("Property 6 failed: seed $seed [$log]: prefix ended in ${r.ctl.getState()}")
            r.ctl.onStopTapped()
            val atStop = r.rec.elapsedMs()
            log += " stop@$atStop"
            val doneAt = rng.intIn(0, P6_AFTER_STEPS - 1)
            for (s in 0 until P6_AFTER_STEPS) {
                if (s == doneAt) {
                    r.ctl.onSummaryDone()
                    log += " done"
                }
                val ms = rng.intIn(1, 60000)
                r.pass(ms.toLong())
                log += " w$ms"
                val got = r.ctl.summaryElapsedMs()
                if (got != atStop) fail("Property 6 failed: seed $seed [$log]: state ${r.ctl.getState()} summaryElapsedMs $got, expected $atStop")
            }
            if (log.contains("fullTime")) ftIters++
            r.ctl.onResumeChosen()
            r.pass(rng.intIn(1, 10000).toLong())
            val live = r.ctl.snapshot().elapsedTimeMs
            if (r.ctl.getState() != Id.PLAYING || r.ctl.summaryElapsedMs() != live) {
                fail("Property 6 failed: seed $seed [$log]: after Resume state ${r.ctl.getState()} summaryElapsedMs ${r.ctl.summaryElapsedMs()}, expected live $live")
            }
        }
        assertTrue(ftIters > 0, "Property 6: no iteration went through FULL_TIME")
    }

    // ---- Property 7 -----------------------------------------------------------

    private fun live(r: ElRig) = r.ctl.summaryElapsedMs() == r.ctl.snapshot().elapsedTimeMs

    private fun endHalf(r: ElRig, exp: MutableList<String>) {
        r.ctl.onEndHalfConfirmed()
        exp.add("setLapFields")
        if (r.ctl.getState() == Id.SUMMARY) exp.add("stop")
    }

    private fun kickoffNext(r: ElRig, exp: MutableList<String>) {
        r.ctl.onButton()
        exp.addAll(listOf("setLapFields", "addLap"))
    }

    private fun step(rng: Prng, r: ElRig, exp: MutableList<String>, maxPeriod: Int): String {
        val st = r.ctl.getState()
        val k = rng.intIn(0, 3)
        if (k == 0) return "w"
        if (st == Id.HALFTIME) {
            kickoffNext(r, exp)
            return "kickoff"
        }
        if (k == 1) {
            r.ctl.onButton()
            return if (st == Id.PLAYING) "pause" else "resume"
        }
        if (k == 2) {
            r.ctl.onGoal(rng.bool())
            exp.add("setSessionFields")
            return "goal"
        }
        if (r.ctl.getPeriod() < maxPeriod) {
            endHalf(r, exp)
            return "endHalf"
        }
        return "w"
    }

    private fun finish(rng: Prng, r: ElRig, exp: MutableList<String>, want: Int, held: LongArray): Int {
        var kind = want
        var st = r.ctl.getState()
        if (kind == K_ENDED_AT_HALFTIME && st != Id.HALFTIME && r.ctl.getPeriod() >= r.ctl.numPeriods()) kind = K_FINISHED
        if (kind == K_FINISHED) {
            while (r.ctl.getPeriod() < r.ctl.numPeriods() || r.ctl.getState() == Id.HALFTIME) {
                if (r.ctl.getState() == Id.HALFTIME) kickoffNext(r, exp) else endHalf(r, exp)
                r.pass(rng.intIn(0, 90000).toLong())
            }
            if (r.ctl.getState() == Id.PLAYING && rng.bool()) {
                r.ctl.onButton()
                r.pass(rng.intIn(0, 30000).toLong())
            }
            endHalf(r, exp)
        } else if (kind == K_ENDED_AT_HALFTIME) {
            if (st != Id.HALFTIME) endHalf(r, exp)
            r.pass(rng.intIn(0, 300000).toLong())
            held[0] = r.ctl.halftimeMs()
            r.ctl.onEndMatchConfirmed()
            exp.add("stop")
        } else {
            if (st == Id.HALFTIME) {
                kickoffNext(r, exp)
                st = Id.PLAYING
            }
            if (st == Id.PLAYING) r.ctl.onButton()
            r.ctl.onStopTapped()
            exp.add("stop")
        }
        return kind
    }

    private fun endHalfKo(r: ElRig, exp: MutableList<String>, errs: MutableList<String>) {
        val p = r.ctl.getPeriod()
        val n = r.ctl.numPeriods()
        endHalf(r, exp)
        val want = if (p == n || p == n + 2) Id.FULL_TIME else Id.HALFTIME
        if (r.ctl.getState() != want || r.ctl.getPeriod() != p) {
            errs.add("End half at p $p (n $n) gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected $want")
        }
    }

    private fun extraTime(r: ElRig, exp: MutableList<String>, errs: MutableList<String>) {
        val p = r.ctl.getPeriod()
        r.ctl.onExtraTimeChosen()
        exp.add("setKnockoutFields")
        if (r.ctl.getState() != Id.HALFTIME || r.ctl.getPeriod() != p) {
            errs.add("Extra time gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected HALFTIME p $p")
        }
    }

    private fun kickoffKo(r: ElRig, exp: MutableList<String>, errs: MutableList<String>) {
        val p = r.ctl.getPeriod()
        kickoffNext(r, exp)
        if (r.ctl.getState() != Id.PLAYING || r.ctl.getPeriod() != p + 1) {
            errs.add("kickoff gave state ${r.ctl.getState()} p ${r.ctl.getPeriod()}, expected PLAYING p ${p + 1}")
        }
    }

    private fun stepKo(rng: Prng, r: ElRig, exp: MutableList<String>, errs: MutableList<String>): String {
        val st = r.ctl.getState()
        val k = rng.intIn(0, 3)
        if (k == 0) return "w"
        if (st == Id.HALFTIME) {
            kickoffKo(r, exp, errs)
            return "kickoff"
        }
        if (st == Id.FULL_TIME) {
            extraTime(r, exp, errs)
            return "et"
        }
        if (k == 1) {
            r.ctl.onButton()
            return if (st == Id.PLAYING) "pause" else "resume"
        }
        if (k == 2) {
            r.ctl.onGoal(rng.bool())
            exp.add("setSessionFields")
            return "goal"
        }
        if (r.ctl.getPeriod() < r.ctl.numPeriods() + 2) {
            endHalfKo(r, exp, errs)
            return "endHalf"
        }
        return "w"
    }

    private fun toFullTimeKo(rng: Prng, r: ElRig, exp: MutableList<String>, errs: MutableList<String>) {
        var guard = 0
        while (guard < 20 && errs.isEmpty()) {
            val st = r.ctl.getState()
            if (st == Id.FULL_TIME) {
                if (r.ctl.getPeriod() == r.ctl.numPeriods() && rng.bool()) extraTime(r, exp, errs) else return
            } else if (st == Id.HALFTIME) {
                kickoffKo(r, exp, errs)
            } else {
                if (st == Id.PLAYING && rng.bool()) {
                    r.ctl.onButton()
                    r.pass(rng.intIn(0, 30000).toLong())
                }
                endHalfKo(r, exp, errs)
            }
            r.pass(rng.intIn(0, 90000).toLong())
            guard++
        }
        if (errs.isEmpty() && r.ctl.getState() != Id.FULL_TIME) errs.add("did not reach FULL_TIME, state ${r.ctl.getState()}")
    }

    private fun finishKo(rng: Prng, r: ElRig, exp: MutableList<String>, want: Int, held: LongArray, errs: MutableList<String>): Int {
        var kind = want
        var st = r.ctl.getState()
        val n = r.ctl.numPeriods()
        if (kind == K_ENDED_AT_HALFTIME && st != Id.HALFTIME && st != Id.FULL_TIME && r.ctl.getPeriod() == n + 2) kind = K_FINISHED
        if (kind == K_ENDED_AT_HALFTIME) {
            if (st == Id.PLAYING || st == Id.PAUSED) endHalfKo(r, exp, errs)
            if (r.ctl.getState() == Id.FULL_TIME) extraTime(r, exp, errs)
            r.pass(rng.intIn(0, 300000).toLong())
            held[0] = r.ctl.halftimeMs()
            r.ctl.onEndMatchConfirmed()
            exp.add("stop")
        } else if (kind == K_STOPPED) {
            if (st == Id.FULL_TIME) {
                extraTime(r, exp, errs)
                st = Id.HALFTIME
            }
            if (st == Id.HALFTIME) {
                kickoffKo(r, exp, errs)
                st = Id.PLAYING
            }
            if (st == Id.PLAYING) r.ctl.onButton()
            r.ctl.onStopTapped()
            exp.add("stop")
        } else {
            toFullTimeKo(rng, r, exp, errs)
            if (kind == K_FINISHED) {
                if (rng.bool()) r.ctl.onEndMatchConfirmed() else r.ctl.onFullTimeEndMatch()
                exp.add("stop")
            } else {
                r.ctl.onPenaltiesChosen()
                if (r.ctl.getState() != Id.SHOOTOUT) errs.add("Penalties gave state ${r.ctl.getState()}, expected SHOOTOUT")
                var kicks = 0
                val steps = rng.intIn(0, 8)
                for (i in 0 until steps) {
                    if (kicks > 0 && rng.intIn(0, 3) == 0) {
                        if (r.ctl.onUndoKick()) {
                            exp.add("setKnockoutFields")
                            kicks--
                        } else {
                            errs.add("Undo kick with $kicks Kicks returned false")
                        }
                    } else {
                        r.ctl.onKick(rng.bool(), rng.bool())
                        exp.add("setKnockoutFields")
                        kicks++
                    }
                    r.pass(rng.intIn(0, 30000).toLong())
                }
                val sh = r.ctl.shootout()
                if (sh == null || sh.size() != kicks) errs.add("Shootout size ${sh?.size() ?: -1}, expected $kicks")
                held[1] = kicks.toLong()
                r.ctl.onEndShootoutConfirmed()
                exp.addAll(listOf("setKnockoutFields", "stop"))
            }
        }
        return kind
    }

    /** Reference log without the Garmin field calls (Kotlin logs lifecycle calls only). */
    private fun lifecycle(exp: List<String>) = exp.filterNot { it.startsWith("set") }

    @Test
    fun elapsedPreservationProperty() {
        val kinds = IntArray(4)
        val expReason = listOf(EndReason.FINISHED, EndReason.ENDED_AT_HALFTIME, EndReason.STOPPED, EndReason.ENDED_AT_SHOOTOUT)
        for (it in 0 until P7_ITERATIONS) {
            val seed = P7_SEED + it
            val rng = Prng(seed)
            val r = ElRig(rng.intIn(2, 4), rng.intIn(1, 5))
            val koRng = Prng(seed + KO_OFFSET)
            val ko = koRng.intIn(0, 2) == 0
            if (ko) r.ctl.applyKnockout(true)
            val errs = mutableListOf<String>()
            val exp = mutableListOf<String>()
            r.ctl.onButton()
            exp.addAll(if (ko) listOf("create", "setSessionFields", "setKnockoutFields", "start") else listOf("create", "setSessionFields", "start"))
            var log = if (ko) "ko kickoff" else "kickoff"
            val want = if (ko) koRng.intIn(0, 3) else it % 3
            val maxPeriod = if (want == K_ENDED_AT_HALFTIME) r.ctl.numPeriods() - 1 else r.ctl.numPeriods()
            fun bad(msg: String): Nothing = fail("Property 7 failed: seed $seed [$log]: $msg")
            for (i in 0 until P7_PREFIX_STEPS) {
                log += " " + (if (ko) stepKo(rng, r, exp, errs) else step(rng, r, exp, maxPeriod))
                if (errs.isNotEmpty()) bad(errs[0])
                val ms = rng.intIn(0, 120000)
                r.pass(ms.toLong())
                log += " w$ms"
                if (!live(r)) bad("state ${r.ctl.getState()} summaryElapsedMs ${r.ctl.summaryElapsedMs()} != snapshot ${r.ctl.snapshot().elapsedTimeMs}")
            }
            val held = LongArray(2)
            val kind = if (ko) finishKo(rng, r, exp, want, held, errs) else finish(rng, r, exp, want, held)
            if (errs.isNotEmpty()) bad(errs[0])
            kinds[kind]++
            val atEnd = r.rec.elapsedMs()
            val clockAtEnd = r.ctl.clockMs()
            log += " end kind $kind @$atEnd"
            if (r.ctl.getState() != Id.SUMMARY || r.ctl.endReason() != expReason[kind]) {
                bad("after end state ${r.ctl.getState()} reason ${r.ctl.endReason()}")
            }
            var after = 0L
            val doneAt = rng.intIn(0, P7_AFTER_STEPS - 1)
            for (s in 0 until P7_AFTER_STEPS) {
                if (s == doneAt) {
                    r.ctl.onSummaryDone()
                    log += " done"
                }
                val ms = rng.intIn(1, 60000)
                r.pass(ms.toLong())
                after += ms
                log += " w$ms"
                if (kind != K_STOPPED && r.ctl.summaryElapsedMs() != atEnd) {
                    bad("state ${r.ctl.getState()} summaryElapsedMs ${r.ctl.summaryElapsedMs()}, expected frozen $atEnd")
                }
                val expClock = if (kind == K_STOPPED) clockAtEnd + after else clockAtEnd
                if (r.ctl.clockMs() != expClock) bad("clock ${r.ctl.clockMs()}, expected $expClock")
            }
            r.ctl.onResumeChosen()
            exp.add("start")
            log += " resume"
            val clockNow = if (kind == K_STOPPED) clockAtEnd + after else clockAtEnd
            when (kind) {
                K_ENDED_AT_HALFTIME -> if (r.ctl.getState() != Id.HALFTIME || r.ctl.halftimeMs() != held[0]) {
                    bad("Resume gave state ${r.ctl.getState()} halftime ${r.ctl.halftimeMs()}, expected HALFTIME ${held[0]}")
                }
                K_ENDED_AT_SHOOTOUT -> {
                    val sh = r.ctl.shootout()
                    if (r.ctl.getState() != Id.SHOOTOUT || r.ctl.clockMs() != clockAtEnd || sh == null || sh.size().toLong() != held[1]) {
                        bad("Resume gave state ${r.ctl.getState()} clock ${r.ctl.clockMs()} kicks ${sh?.size()}")
                    }
                }
                else -> if (r.ctl.getState() != Id.PLAYING || r.ctl.clockMs() != clockNow) {
                    bad("Resume gave state ${r.ctl.getState()} clock ${r.ctl.clockMs()}, expected PLAYING $clockNow")
                }
            }
            val d = rng.intIn(1, 30000).toLong()
            r.pass(d)
            log += " w$d"
            when (kind) {
                K_ENDED_AT_HALFTIME -> if (r.ctl.halftimeMs() != held[0] + d || r.ctl.clockMs() != clockAtEnd) {
                    bad("halftime ${r.ctl.halftimeMs()} clock ${r.ctl.clockMs()}, expected ${held[0] + d} / $clockAtEnd")
                }
                K_ENDED_AT_SHOOTOUT -> if (r.ctl.clockMs() != clockAtEnd) bad("Shootout clock ${r.ctl.clockMs()}, expected $clockAtEnd")
                else -> if (r.ctl.clockMs() != clockNow + d) bad("clock ${r.ctl.clockMs()}, expected ${clockNow + d}")
            }
            if (!live(r)) bad("after Resume summaryElapsedMs ${r.ctl.summaryElapsedMs()} != snapshot ${r.ctl.snapshot().elapsedTimeMs}")
            if (r.rec.calls != lifecycle(exp)) bad("recorder log ${r.rec.calls} != reference ${lifecycle(exp)}")
        }
        assertTrue(kinds[K_FINISHED] > 0 && kinds[K_ENDED_AT_HALFTIME] > 0 && kinds[K_STOPPED] > 0, "Property 7: vacuous run ${kinds.toList()}")
    }
}
