package futbol.core.testfakes

import futbol.core.MatchState

/**
 * Random Match intents for the decision 3 C property tests (Properties 11 to 13). [next] draws an
 * [Op] (with its time step and metric values) from [rng], so two rigs given the same ops stay in
 * step. [finishOp] gives the op that moves a Match towards PreMatch (end of half, end of Match,
 * Summary done, Save or Discard). Lock is never used, so every intent the state allows runs.
 */
class MatchDriver(private val rng: Prng) {
    data class Op(
        val name: String,
        val ms: Long = 0,
        val home: Boolean = false,
        val scored: Boolean = false,
        /** Metric update applied before the op (sometimes outside 20..250); null keeps the value. */
        val hr: Int? = null,
        val hrNull: Boolean = false,
        val addDistanceM: Double = 0.0,
        val distanceNull: Boolean = false,
    )

    private val names = listOf(
        "tick", "tick", "tick", "button", "goal", "undoGoal", "stopTap", "resumeTap", "endHalf", "endMatch",
        "fullTimeEndMatch", "extraTime", "penalties", "kick", "kick", "undoKick", "endShootout", "summaryDone",
        "resume", "save", "discard",
    )

    fun next(): Op {
        val n = rng.pick(names)
        val hrRoll = rng.intIn(0, 9)
        val distRoll = rng.intIn(0, 9)
        return Op(
            name = n,
            ms = if (n == "tick") rng.intIn(1, 20) * 1000L else 0L,
            home = rng.bool(),
            scored = rng.bool(),
            hr = when {
                hrRoll < 6 -> rng.intIn(40, 200)
                hrRoll == 8 -> rng.pick(listOf(10, 19, 251, 255))
                else -> null
            },
            hrNull = hrRoll == 9,
            addDistanceM = if (distRoll < 6) rng.intIn(0, 80).toDouble() + rng.intIn(0, 9) / 10.0 else 0.0,
            distanceNull = distRoll == 9,
        )
    }

    /** The op that moves [state] towards PreMatch; Save or Discard at random in the Save menu. */
    fun finishOp(state: MatchState.Id): Op = Op(
        when (state) {
            MatchState.Id.PLAYING, MatchState.Id.PAUSED -> "endHalf"
            MatchState.Id.HALFTIME, MatchState.Id.FULL_TIME -> "endMatch"
            MatchState.Id.SHOOTOUT -> "endShootout"
            MatchState.Id.SUMMARY -> "summaryDone"
            MatchState.Id.SAVE_MENU -> if (rng.bool()) "save" else "discard"
            MatchState.Id.PRE_MATCH -> "button"
        },
    )

    companion object {
        /** Runs [op] on [r]: metrics first, then the intent (a tick op advances time in 1 s ticks). */
        fun run(r: ControllerRig, op: Op) {
            if (op.hrNull) r.met.hr = null else if (op.hr != null) r.met.hr = op.hr
            if (op.distanceNull) r.met.distanceM = null
            else if (op.addDistanceM > 0) r.met.distanceM = (r.met.distanceM ?: 0.0) + op.addDistanceM
            val c = r.ctl
            when (op.name) {
                "tick" -> r.run(op.ms)
                "button" -> c.onButton()
                "goal" -> c.onGoal(op.home)
                "undoGoal" -> c.onUndoGoal()
                "stopTap" -> c.onStopTapped()
                "resumeTap" -> c.onResumeTapped()
                "endHalf" -> c.onEndHalfConfirmed()
                "endMatch" -> c.onEndMatchConfirmed()
                "fullTimeEndMatch" -> c.onFullTimeEndMatch()
                "extraTime" -> c.onExtraTimeChosen()
                "penalties" -> c.onPenaltiesChosen()
                "kick" -> c.onKick(op.home, op.scored)
                "undoKick" -> c.onUndoKick()
                "endShootout" -> c.onEndShootoutConfirmed()
                "summaryDone" -> c.onSummaryDone()
                "resume" -> c.onResumeChosen()
                "save" -> c.onSaveChosen()
                "discard" -> c.onDiscardConfirmed()
                else -> error("unknown op ${op.name}")
            }
        }
    }
}
