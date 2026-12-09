package futbol.core

import futbol.core.MatchState.Id
import futbol.core.testfakes.ControllerRig
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.fail

// Port of garmin/test/MatchControllerP17Test.mc.
// Feature: futbol-activity-tracker, Property 17: Position recording
//
// For any valid position p, the session position fact written before save() equals p (0 for
// None), and no other controller output differs between twin runs A (default None) and B
// (random applyPosition(v), v in -1..5 or null) driven by the same intents.
// Same seeds and op table as the Garmin test.
// Re-expressed: a `setSessionFields` push is one `updateFacts` call; the Garmin call log
// "without setSessionFields" is the Kotlin lifecycle log (which never contains updateFacts);
// `rec.position` is `rec.facts.position`; the other session and lap fields and `closedLaps`
// are compared as whole `MatchFacts` (current facts and `factsAtLapClose`) with position
// masked to 0. "Stored value" checks compare the whole store map (rejected values) and the
// position read back by a fresh SettingsModel (accepted values), so they do not depend on
// the store key.
// **Validates: Requirements 11.3, 11.4, 11.5**
class MatchControllerP17Test {
    private class Model {
        var state = Id.PRE_MATCH
        var period = 0
        var numPeriods = 2
        var endedAtHt = false
        var lockedOn = false
        var position = 0
        var extraPushes = 0

        fun inSession(): Boolean = state != Id.PRE_MATCH

        fun minNumPeriods(): Int = when (state) {
            Id.PLAYING, Id.PAUSED, Id.SUMMARY, Id.SAVE_MENU -> period
            Id.HALFTIME -> period + 1
            else -> 1
        }

        fun reset() {
            endedAtHt = false
            state = Id.PRE_MATCH
            period = 0
            lockedOn = false
        }

        fun button(createFails: Boolean) {
            when (state) {
                Id.PRE_MATCH -> if (!createFails) {
                    state = Id.PLAYING
                    period = 1
                    lockedOn = false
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
                lockedOn = false
            }
        }

        fun endHalf() {
            if (state != Id.PLAYING && state != Id.PAUSED) return
            if (period < numPeriods) {
                state = Id.HALFTIME
            } else {
                state = Id.SUMMARY
                lockedOn = false
            }
        }

        fun summaryDone() {
            if (state == Id.SUMMARY) state = Id.SAVE_MENU
        }

        fun endMatch() {
            if (state == Id.HALFTIME) {
                state = Id.SUMMARY
                lockedOn = false
                endedAtHt = true
            }
        }

        fun resumeChosen() {
            if (state == Id.SAVE_MENU && endedAtHt) {
                state = Id.HALFTIME
                endedAtHt = false
                if (numPeriods <= period) numPeriods = period + 1
            } else if (state == Id.SAVE_MENU) {
                state = Id.PLAYING
            }
        }

        fun finish(success: Boolean): Boolean {
            if (state == Id.SAVE_MENU && success) {
                reset()
                return true
            }
            return false
        }

        fun setLocked(on: Boolean) {
            if (!on) {
                lockedOn = false
            } else if (state == Id.PLAYING || state == Id.PAUSED || state == Id.HALFTIME) {
                lockedOn = true
            }
        }

        fun numPeriodsOk(v: Int): Boolean = v >= maxOf(1, minNumPeriods()) && v <= 4

        fun positionOk(v: Any?): Boolean = v is Int && v >= 0 && v <= 4
    }

    private companion object {
        const val ITERATIONS_PER_TEST = 25
        const val STEPS = 60
        const val SEED = 170000
    }

    private fun MatchFacts?.masked(): MatchFacts? = this?.copy(position = 0)

    private fun eqStats(x: PeriodStats, y: PeriodStats): Boolean =
        x.period == y.period && x.durationMs == y.durationMs && x.stoppageMs == y.stoppageMs &&
            x.playingMs == y.playingMs && x.distanceM == y.distanceM && x.avgHr == y.avgHr &&
            x.maxHr == y.maxHr && x.maxSpeedMps == y.maxSpeedMps

    private fun compareTwins(a: ControllerRig, b: ControllerRig): String? {
        val ca = a.ctl
        val cb = b.ctl
        if (ca.getState() != cb.getState() || ca.getPeriod() != cb.getPeriod() || ca.endReason() != cb.endReason()) {
            return "state/period/endReason differ: A ${ca.getState()}/${ca.getPeriod()}/${ca.endReason()} " +
                "B ${cb.getState()}/${cb.getPeriod()}/${cb.endReason()}"
        }
        if (ca.isLocked() != cb.isLocked() || ca.startFailed() != cb.startFailed()) return "lock/startFailed differ"
        if (ca.clockMs() != cb.clockMs() || ca.stoppageMs() != cb.stoppageMs()) {
            return "clock differs: A ${ca.clockMs()} B ${cb.clockMs()}"
        }
        if (ca.periodPlayingMs() != cb.periodPlayingMs() || ca.totalPlayingMs() != cb.totalPlayingMs() ||
            ca.halftimeMs() != cb.halftimeMs() || ca.minNumPeriods() != cb.minNumPeriods()
        ) return "playing/halftime/minNumPeriods differ"
        if (ca.homeScore() != cb.homeScore() || ca.awayScore() != cb.awayScore() ||
            ca.scoreEnabled() != cb.scoreEnabled()
        ) return "score differs"
        if (a.alr.endOfHalfCount != b.alr.endOfHalfCount || a.alr.goalTickCount != b.alr.goalTickCount) {
            return "alerts differ: A ${a.alr.endOfHalfCount}/${a.alr.goalTickCount} " +
                "B ${b.alr.endOfHalfCount}/${b.alr.goalTickCount}"
        }
        if (a.gps.enabled != b.gps.enabled || a.gps.enableCalls != b.gps.enableCalls ||
            a.gps.disableCalls != b.gps.disableCalls
        ) return "GPS differs"
        val ra = a.rec
        val rb = b.rec
        if (ra.started != rb.started || ra.recording != rb.recording || ra.saved != rb.saved ||
            ra.discarded != rb.discarded || ra.timerMs() != rb.timerMs()
        ) return "recorder status differs"
        if (ra.facts.masked() != rb.facts.masked()) return "non-position facts differ: A ${ra.facts} B ${rb.facts}"
        if (ra.factsAtLapClose.size != rb.factsAtLapClose.size) return "closed lap count differs"
        for (i in ra.factsAtLapClose.indices) {
            if (ra.factsAtLapClose[i].masked() != rb.factsAtLapClose[i].masked()) return "closed lap $i differs"
        }
        val sa = ca.periodStats()
        val sb = cb.periodStats()
        if (sa.size != sb.size) return "periodStats count differs"
        for (j in sa.indices) if (!eqStats(sa[j], sb[j])) return "periodStats $j differ"
        if (ca.snapshot().timerTimeMs != cb.snapshot().timerTimeMs || ca.snapshot().distanceM != cb.snapshot().distanceM) {
            return "snapshot differs"
        }
        if (ra.calls != rb.calls) return "recorder call log differs: A ${ra.calls} B ${rb.calls}"
        return null
    }

    private fun checkModel(b: ControllerRig, m: Model, aPushes: Int): String? {
        val c = b.ctl
        if (c.getState() != m.state || c.getPeriod() != m.period) {
            return "B state/period ${c.getState()}/${c.getPeriod()} != model ${m.state}/${m.period}"
        }
        if (m.inSession() && b.rec.facts?.position != m.position) {
            return "recorder position ${b.rec.facts?.position} != ${m.position} in Session"
        }
        if (b.settings.position() != m.position) return "setting ${b.settings.position()} != ${m.position}"
        if (b.rec.updateFactsCount != aPushes + m.extraPushes) {
            return "B updateFacts ${b.rec.updateFactsCount} != A $aPushes + ${m.extraPushes}"
        }
        return null
    }

    private fun storedPosition(r: ControllerRig): Int = SettingsModel(r.store).also { it.load() }.position()

    private fun stepPosition(rng: Prng, b: ControllerRig, m: Model): String {
        val a = rng.intIn(-1, 6)
        val v: Int? = if (a == 6) null else a
        val op = "position $v"
        val callsBefore = b.rec.calls.size
        val factsBefore = b.rec.updateFactsCount
        val storeBefore = b.store.data.toMap()
        val ok = b.ctl.applyPosition(v)
        val addedCalls = b.rec.calls.size - callsBefore
        val addedFacts = b.rec.updateFactsCount - factsBefore
        if (!m.positionOk(v)) {
            if (ok) return "!$op: invalid value accepted"
            if (addedCalls != 0 || addedFacts != 0) return "!$op: rejected value touched the recorder"
            if (b.store.data != storeBefore) return "!$op: rejected value stored"
            return "$op rejected"
        }
        if (!ok) return "!$op: valid value rejected"
        m.position = v!!
        if (storedPosition(b) != m.position) return "!$op: stored ${storedPosition(b)}"
        if (m.inSession()) {
            m.extraPushes++
            if (addedCalls != 0 || addedFacts != 1) {
                return "!$op: $addedCalls lifecycle calls / $addedFacts updateFacts during Session, expected 0 / 1"
            }
            if (b.rec.facts?.position != m.position) return "!$op: recorder position ${b.rec.facts?.position}"
        } else if (addedCalls != 0 || addedFacts != 0) {
            return "!$op: PreMatch change touched the recorder"
        }
        return op
    }

    private fun stepBoth(rng: Prng, a: ControllerRig, b: ControllerRig, m: Model): String {
        val rigs = listOf(a, b)
        val k = rng.intIn(0, 41)
        if (k >= 40) {
            a.ctl.onEndMatchConfirmed(); b.ctl.onEndMatchConfirmed(); m.endMatch()
            return "endMatch"
        } else if (k < 9) {
            val cf = m.state == Id.PRE_MATCH && rng.intIn(0, 4) == 0
            for (r in rigs) {
                r.rec.failCreate = cf
                r.ctl.onButton()
                r.rec.failCreate = false
            }
            val kickoff = m.state == Id.PRE_MATCH && !cf
            m.button(cf)
            if (kickoff && (b.rec.facts?.position != m.position || a.rec.facts?.position != 0)) {
                return "!kickoff: positions A ${a.rec.facts?.position} B ${b.rec.facts?.position}, expected 0 / ${m.position}"
            }
            return "button" + (if (cf) " createFail" else "")
        } else if (k < 10) {
            a.ctl.onResumeTapped(); b.ctl.onResumeTapped(); m.resumeTap(); return "resumeTap"
        } else if (k < 11) {
            a.ctl.onStopTapped(); b.ctl.onStopTapped(); m.stopTap(); return "stopTap"
        } else if (k < 15) {
            a.ctl.onEndHalfConfirmed(); b.ctl.onEndHalfConfirmed(); m.endHalf(); return "endHalf"
        } else if (k < 16) {
            a.ctl.onSummaryDone(); b.ctl.onSummaryDone(); m.summaryDone(); return "summaryDone"
        } else if (k < 17) {
            a.ctl.onResumeChosen(); b.ctl.onResumeChosen(); m.resumeChosen(); return "resumeChosen"
        } else if (k < 19) {
            val sf = rng.intIn(0, 2) == 0
            val res = rigs.map { r ->
                r.rec.failSave = sf
                val x = r.ctl.onSaveChosen()
                r.rec.failSave = false
                x
            }
            val ended = m.finish(!sf)
            val op = "save fail=$sf"
            if (res[0] != res[1] || res[1] != ended) return "!$op: results A ${res[0]} B ${res[1]}, model $ended"
            if (ended && (b.rec.facts?.position != m.position || a.rec.facts?.position != 0 || !b.rec.saved)) {
                return "!$op: saved positions A ${a.rec.facts?.position} B ${b.rec.facts?.position}, expected 0 / ${m.position}"
            }
            return op
        } else if (k < 20) {
            val df = rng.intIn(0, 2) == 0
            val dres = rigs.map { r ->
                r.rec.failDiscard = df
                val x = r.ctl.onDiscardConfirmed()
                r.rec.failDiscard = false
                x
            }
            val dEnded = m.finish(!df)
            if (dres[0] != dres[1] || dres[1] != dEnded) return "!discard fail=$df: results differ"
            return "discard fail=$df"
        } else if (k < 22) {
            val on = rng.bool()
            a.ctl.setLocked(on); b.ctl.setLocked(on); m.setLocked(on)
            return "setLocked $on"
        } else if (k < 24) {
            val home = rng.bool()
            a.ctl.onGoal(home); b.ctl.onGoal(home)
            return "goal $home"
        } else if (k < 25) {
            if (a.ctl.onUndoGoal() != b.ctl.onUndoGoal()) return "!undo: results differ"
            return "undo"
        } else if (k < 26) {
            val np = rng.intIn(0, 5)
            val want = m.numPeriodsOk(np)
            val ra = a.ctl.applyNumPeriods(np)
            val rb = b.ctl.applyNumPeriods(np)
            if (ra != rb || rb != want) return "!numPeriods $np: results A $ra B $rb, model $want"
            if (want) m.numPeriods = np
            return "numPeriods $np"
        } else if (k < 28) {
            val len = rng.intIn(0, 61)
            if (a.ctl.applyHalfLength(len) != b.ctl.applyHalfLength(len)) return "!halfLength $len: results differ"
            return "halfLength $len"
        } else if (k < 29) {
            val se = rng.bool()
            a.ctl.applyScoreEnabled(se); b.ctl.applyScoreEnabled(se)
            return "scoreEnabled $se"
        } else if (k < 30) {
            val hr: Int? = if (rng.intIn(0, 3) == 0) null else rng.intIn(60, 200)
            val dist: Double? = if (rng.intIn(0, 3) == 0) null else rng.intIn(0, 12000).toDouble()
            val spd: Double? = if (rng.intIn(0, 3) == 0) null else rng.intIn(0, 90) / 10.0
            for (r in rigs) {
                r.met.hr = hr
                r.met.distanceM = dist
                r.met.speedMps = spd
            }
            return "metrics hr=$hr d=$dist v=$spd"
        } else if (k < 32) {
            a.ctl.tick(); b.ctl.tick(); return "tick"
        } else if (k < 34) {
            val over = a.settings.halfLength() * 60000L + rng.intIn(0, 10 * 60000)
            a.time.advance(over); b.time.advance(over)
            a.ctl.tick(); b.ctl.tick()
            return "overrun $over"
        } else if (k == 34 && rng.intIn(0, 3) == 0) {
            val wasSession = m.inSession()
            a.ctl.onAppExit(); b.ctl.onAppExit()
            if (wasSession) {
                m.reset()
                if (b.rec.facts?.position != m.position || a.rec.facts?.position != 0 || !b.rec.saved) {
                    return "!appExit: saved positions A ${a.rec.facts?.position} B ${b.rec.facts?.position}, expected 0 / ${m.position}"
                }
            }
            return "appExit"
        }
        val ms = if (rng.intIn(0, 3) == 0) rng.intIn(0, 1000) else rng.intIn(0, 10 * 60000)
        val t = rng.bool()
        for (r in rigs) {
            r.time.advance(ms.toLong())
            if (t) r.ctl.tick()
        }
        return "advance $ms" + (if (t) " +tick" else "")
    }

    private fun run(from: Int, count: Int) {
        var inSessionChanges = 0
        var kickoffs = 0
        for (it in from until from + count) {
            val seed = SEED + it
            val rng = Prng(seed)
            val t0 = rng.intIn(0, 1000000).toLong()
            val a = ControllerRig(startMs = t0)
            val b = ControllerRig(startMs = t0)
            val m = Model()
            for (s in 1..STEPS) {
                val wasSession = m.inSession()
                val wasPreMatch = m.state == Id.PRE_MATCH
                val pushesBefore = m.extraPushes
                val op = if (rng.intIn(0, 5) == 0) stepPosition(rng, b, m) else stepBoth(rng, a, b, m)
                if (op.startsWith("!")) fail("Property 17 failed: seed $seed, step $s (${op.substring(1)}): step check")
                if (m.extraPushes > pushesBefore && wasSession) inSessionChanges++
                if (wasPreMatch && m.state != Id.PRE_MATCH) kickoffs++
                (compareTwins(a, b) ?: checkModel(b, m, a.rec.updateFactsCount))?.let {
                    fail("Property 17 failed: seed $seed, step $s ($op): $it")
                }
            }
            if (storedPosition(b) != m.position) {
                fail("Property 17 failed: seed $seed, step $STEPS (reload): reloaded position ${storedPosition(b)} != ${m.position}")
            }
        }
        if (inSessionChanges == 0 || kickoffs == 0) {
            fail("Property 17: vacuous run in seeds ${SEED + from}..${SEED + from + count - 1} " +
                "($kickoffs kickoffs, $inSessionChanges in-Session changes)")
        }
    }

    @Test
    fun positionRecordingSeeds0() = run(0, ITERATIONS_PER_TEST)

    @Test
    fun positionRecordingSeeds1() = run(ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun positionRecordingSeeds2() = run(2 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun positionRecordingSeeds3() = run(3 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)

    @Test
    fun positionRecordingSeeds4() = run(4 * ITERATIONS_PER_TEST, ITERATIONS_PER_TEST)
}
