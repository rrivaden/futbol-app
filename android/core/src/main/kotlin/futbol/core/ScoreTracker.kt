package futbol.core

/**
 * Team score tracking, ported from garmin/source/core/ScoreTracker.mc (Req 12.2-12.4).
 * Goals are an ordered history (true = home) so [undo] removes the most recent goal of either
 * side. Each side is capped at [MAX_GOALS] (FIT uint8); [addGoal] at the cap is a no-op and
 * pushes nothing.
 */
class ScoreTracker {
    companion object {
        const val MAX_GOALS = 255
    }

    private val history = ArrayList<Boolean>()
    private var home = 0
    private var away = 0

    /** Adds one goal to home (true) or away (false). Ignored at the per-side cap. */
    fun addGoal(home: Boolean) {
        if (home) {
            if (this.home >= MAX_GOALS) return
            this.home += 1
        } else {
            if (away >= MAX_GOALS) return
            away += 1
        }
        history.add(home)
    }

    /** Removes the most recent goal. False and no change if empty. */
    fun undo(): Boolean {
        if (history.isEmpty()) return false
        val last = history.removeAt(history.size - 1)
        if (last) home -= 1 else away -= 1
        return true
    }

    fun home(): Int = home

    fun away(): Int = away
}
