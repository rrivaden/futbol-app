package futbol.core

import futbol.core.MatchState.EndReason
import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP16Test.mc.
// Feature: futbol-activity-tracker, Property 16: Score increment and undo
//
// For any sequence of goals and undos, home() and away() equal the counts in the remaining
// history, undo() on an empty history returns false and changes nothing, and the recorder's
// current facts carry the current scores. With score tracking off, taps change nothing and no
// score field is created. A second group of seeds prefills both sides near the 255 cap.
// Same seeds and op table as the Garmin test.
// Re-expressed: a `setSessionFields` push is one `updateFacts` call (`rec.updateFactsCount`);
// `rec.home` / `rec.away` are `rec.facts.home` / `rec.facts.away`; "touched the recorder" is
// a change in the lifecycle log or in updateFactsCount.
// **Validates: Requirements 12.2, 12.3, 12.4, 12.5, 12.7**
class MatchControllerP16Test {
    private class Model(var settingOn: Boolean) {
        var state = Id.PRE_MATCH
        var reason: EndReason? = null
        var period = 0
        var numPeriods = 2
        var endedAtHt = false
        var lockedOn = false
        var history: MutableList<Boolean>? = null
        var scoreOnAtStart = false
        var ticks = 0
        var homeCount = 0
        var awayCount = 0
        var capTaps = 0

        fun inSession(): Boolean = state != Id.PRE_MATCH
        fun inPeriod(): Boolean = state == Id.PLAYING || state == Id.PAUSED
        fun count(side: Boolean): Int = if (side) homeCount else awayCount
        fun home(): Int? = if (history == null) null else count(true)
        fun away(): Int? = if (history == null) null else count(false)
        fun goalAccepted(): Boolean = history != null && !lockedOn && inPeriod()

        fun goal(side: Boolean): Boolean {
            val h = history!!
            if (count(side) >= CAP) {
                capTaps++
                return false
            }
            h.add(side)
            if (side) homeCount++ else awayCount++
            return true
        }

        fun undo(): Boolean {
            val h = history
            if (h == null || !inPeriod() || h.isEmpty()) return false
            val last = h.removeAt(h.size - 1)
            if (last) homeCount-- else awayCount--
            return true
        }

        fun reset() {
            endedAtHt = false
            state = Id.PRE_MATCH
            reason = null
            period = 0
            lockedOn = false
            history = null
            homeCount = 0
            awayCount = 0
        }

        fun button() {
            when (state) {
                Id.PRE_MATCH -> {
                    state = Id.PLAYING
                    period = 1
                    lockedOn = false
                    scoreOnAtStart = settingOn
                    history = if (settingOn) mutableListOf() else null
                    homeCount = 0
                    awayCount = 0
                }
                Id.PLAYING -> state = Id.PAUSED
                Id.PAUSED -> state = Id.PLAYING
                Id.HALFTIME -> {
                    state = Id.PLAYING
                    period += 1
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
                state = Id.SUMMARY
                reason = EndReason.STOPPED
                lockedOn = false
            }
        }

        fun endHalf() {
            if (!inPeriod()) return
            if (period < numPeriods) {
                state = Id.HALFTIME
            } else {
                state = Id.SUMMARY
                reason = EndReason.FINISHED
                lockedOn = false
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                state = Id.SUMMARY
                reason = EndReason.ENDED_AT_HALFTIME
                lockedOn = false
                endedAtHt = true
            }
        }

        fun resumeChosen() {
            if (state == Id.SAVE_MENU && endedAtHt) {
                state = Id.HALFTIME
                reason = null
                endedAtHt = false
                if (numPeriods <= period) numPeriods = period + 1
            } else if (state == Id.SAVE_MENU) {
                state = Id.PLAYING
                reason = null
            }
        }

        fun setLocked(on: Boolean) {
            if (!on) {
                lockedOn = false
            } else if (state == Id.PLAYING || state == Id.PAUSED || state == Id.HALFTIME) {
                lockedOn = true
            }
        }
    }

    private companion object {
        const val CAP = 255
        const val ITERATIONS_PER_TEST = 34
        const val STEPS = 80
        const val SEED = 160000
        const val CAP_ITERATIONS = 10
        const val CAP_STEPS = 40
        const val CAP_SEED = 161000
    }

    private fun doGoal(r: ControllerRig, m: Model, side: Boolean): String? {
        val calls = r.rec.calls.size
        val n = r.rec.updateFactsCount
        val t = r.alr.goalTickCount
        val accepted = m.goalAccepted()
        r.ctl.onGoal(side)
        if (!accepted) {
            if (r.rec.calls.size != calls || r.rec.updateFactsCount != n || r.alr.goalTickCount != t) {
                return "rejected goal touched recorder or vibrated"
            }
            return null
        }
        val recorded = m.goal(side)
        val dn = r.rec.updateFactsCount - n
        val dt = r.alr.goalTickCount - t
        if (recorded) {
            if (dn != 1) return "accepted goal pushed fields $dn times"
            if (dt != 1) return "accepted goal gave $dt goalTicks"
        } else if (dn < 0 || dn > 1 || dt < 0 || dt > 1) {
            return "goal at cap pushed $dn, ticked $dt"
        }
        m.ticks += dt
        return null
    }

    private fun doUndo(r: ControllerRig, m: Model): String? {
        val calls = r.rec.calls.size
        val n = r.rec.updateFactsCount
        val t = r.alr.goalTickCount
        val want = m.undo()
        val got = r.ctl.onUndoGoal()
        if (got != want) return "undo returned $got, model $want"
        if (r.alr.goalTickCount != t) return "undo vibrated"
        if (want) {
            if (r.rec.updateFactsCount != n + 1) return "undo pushed fields ${r.rec.updateFactsCount - n} times"
        } else if (r.rec.calls.size != calls || r.rec.updateFactsCount != n) {
            return "rejected undo touched the recorder"
        }
        return null
    }

    private fun step(rng: Prng, r: ControllerRig, m: Model, goalBias: Boolean): String {
        val c = r.ctl
        var k = rng.intIn(0, 41)
        if (goalBias && k >= 26) k = rng.intIn(0, 13)
        if (k >= 40) {
            c.onEndMatchConfirmed(); m.endMatch(); return "endMatch"
        } else if (k < 10) {
            val side = rng.bool()
            val sideName = if (side) "home" else "away"
            doGoal(r, m, side)?.let { return "!goal $sideName: $it" }
            return "goal $sideName"
        } else if (k < 14) {
            doUndo(r, m)?.let { return "!undo: $it" }
            return "undo"
        } else if (k < 20) {
            if (m.state == Id.PRE_MATCH && rng.bool()) {
                val on = rng.bool()
                c.applyScoreEnabled(on)
                m.settingOn = on
            }
            c.onButton(); m.button()
            return "button"
        } else if (k < 21) {
            c.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 22) {
            c.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 25) {
            c.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 26) {
            c.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 28) {
            c.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 29) {
            val sFail = rng.intIn(0, 2) == 0
            val h = m.home()
            val a = m.away()
            val inMenu = m.state == Id.SAVE_MENU
            r.rec.failSave = sFail
            val saved = c.onSaveChosen()
            r.rec.failSave = false
            if (inMenu && !sFail) {
                val f = r.rec.facts
                if (!saved || !r.rec.saved || f?.home != h || f?.away != a) {
                    return "!save: saved score ${f?.home}-${f?.away} != $h-$a"
                }
                m.reset()
            }
            return "save fail=$sFail"
        } else if (k < 30) {
            val dFail = rng.intIn(0, 2) == 0
            r.rec.failDiscard = dFail
            c.onDiscardConfirmed()
            r.rec.failDiscard = false
            if (m.state == Id.SAVE_MENU && !dFail) m.reset()
            return "discard fail=$dFail"
        } else if (k < 33) {
            val lk = rng.bool()
            c.setLocked(lk); m.setLocked(lk)
            return "setLocked $lk"
        } else if (k < 35) {
            val son = rng.bool()
            val calls = r.rec.calls.size
            val n = r.rec.updateFactsCount
            c.applyScoreEnabled(son)
            m.settingOn = son
            if (r.rec.calls.size != calls || r.rec.updateFactsCount != n) return "!scoreToggle $son: touched the recorder"
            return "scoreToggle $son"
        } else if (k < 36) {
            val np = rng.intIn(1, 4)
            val min = if (m.state == Id.HALFTIME) m.period + 1 else (if (m.inPeriod()) m.period else 1)
            if (np >= min && c.applyNumPeriods(np)) m.numPeriods = np
            return "numPeriods $np"
        }
        val ms = rng.intIn(0, 10 * 60000)
        r.time.advance(ms.toLong())
        c.tick()
        return "advance $ms"
    }

    private fun compare(r: ControllerRig, m: Model): String? {
        val c = r.ctl
        if (c.getState() != m.state || c.getPeriod() != m.period || c.isLocked() != m.lockedOn) {
            return "state/period/lock ${c.getState()}/${c.getPeriod()}/${c.isLocked()} != model " +
                "${m.state}/${m.period}/${m.lockedOn}"
        }
        val h = m.home()
        val a = m.away()
        if (c.scoreEnabled() != (m.history != null)) return "scoreEnabled ${c.scoreEnabled()} != model ${m.history != null}"
        if (c.homeScore() != h || c.awayScore() != a) return "score ${c.homeScore()}-${c.awayScore()} != model $h-$a"
        val sc = c.score()
        if ((sc == null) != (m.history == null) || (sc != null && (sc.home() != h || sc.away() != a))) {
            return "score() tracker disagrees with model"
        }
        if (m.inSession()) {
            val f = r.rec.createdFields
            if (f == null || f.scoreFields != m.scoreOnAtStart) {
                return "created score fields != score on at start (${m.scoreOnAtStart})"
            }
            val facts = r.rec.facts
            if (facts?.home != h || facts?.away != a) return "session fields ${facts?.home}-${facts?.away} != $h-$a"
        }
        if (r.alr.goalTickCount != m.ticks) return "goalTicks ${r.alr.goalTickCount} != accepted goals ${m.ticks}"
        return null
    }

    private fun prefill(r: ControllerRig, m: Model, h: Int, a: Int): String? {
        r.ctl.applyScoreEnabled(true)
        m.settingOn = true
        r.ctl.onButton()
        m.button()
        for (i in 0 until h + a) {
            doGoal(r, m, i < h)?.let { return it }
        }
        return null
    }

    private fun run(base: Int, from: Int, count: Int, steps: Int, nearCap: Boolean) {
        var accepted = 0
        var undone = 0
        var offMatches = 0
        var capHits = 0
        for (it in from until from + count) {
            val seed = base + it
            val rng = Prng(seed)
            val on = rng.bool()
            val r = ControllerRig(scoreOn = on, startMs = rng.intIn(0, 1000000).toLong())
            val m = Model(on)
            val np = rng.intIn(1, 4)
            if (r.ctl.applyNumPeriods(np)) m.numPeriods = np
            if (nearCap) {
                prefill(r, m, rng.intIn(250, 255), rng.intIn(250, 255))?.let {
                    fail("Property 16 failed: seed $seed, step 0 (prefill): $it")
                }
            }
            for (s in 1..steps) {
                val ticksBefore = m.ticks
                val sizeBefore = m.history?.size ?: -1
                val hadHistory = m.history != null
                val startedOff = m.state == Id.PRE_MATCH
                val op = step(rng, r, m, nearCap)
                if (op.startsWith("!")) fail("Property 16 failed: seed $seed, step $s (${op.substring(1)}): step check")
                compare(r, m)?.let { fail("Property 16 failed: seed $seed, step $s ($op): $it") }
                accepted += m.ticks - ticksBefore
                if (op == "undo" && hadHistory && m.history != null && m.history!!.size < sizeBefore) undone++
                if (startedOff && m.inSession() && m.history == null) offMatches++
            }
            capHits += m.capTaps
        }
        if (accepted == 0 || undone == 0 || (!nearCap && offMatches == 0) || (nearCap && capHits == 0)) {
            fail("Property 16: vacuous run for seeds ${base + from}..${base + from + count - 1}: goals $accepted, " +
                "undos $undone, score-off matches $offMatches, cap hits $capHits")
        }
    }

    @Test
    fun scoreUndoSeeds0() = run(SEED, 0, ITERATIONS_PER_TEST, STEPS, false)

    @Test
    fun scoreUndoSeeds1() = run(SEED, ITERATIONS_PER_TEST, ITERATIONS_PER_TEST, STEPS, false)

    @Test
    fun scoreUndoSeeds2() = run(SEED, 2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST, STEPS, false)

    @Test
    fun scoreUndoNearCap() = run(CAP_SEED, 0, CAP_ITERATIONS, CAP_STEPS, true)
}
