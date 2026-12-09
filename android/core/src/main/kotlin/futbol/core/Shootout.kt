package futbol.core

/**
 * Penalty Shootout, ported from garmin/source/core/Shootout.mc (Req 5.5-5.8, 5.12, 5.13, 6.8).
 * Kicks are kept in Kick order, each entry TEAM_AWAY_BIT (away) | SCORED_BIT (scored); the
 * counters stay in step with the list.
 */
class Shootout {
    companion object {
        /** Per team (Req 5.7). */
        const val MAX_KICKS = 30
        private const val TEAM_AWAY_BIT = 1
        private const val SCORED_BIT = 2
    }

    enum class Winner { NONE, HOME, AWAY }

    private val kicks = ArrayList<Int>()
    private var kh = 0
    private var ka = 0
    private var sh = 0
    private var sa = 0

    /** Appends a Kick. False (no change) if that team already has MAX_KICKS. Any order. */
    fun add(home: Boolean, scored: Boolean): Boolean {
        if (home) {
            if (kh >= MAX_KICKS) return false
            kh += 1
            if (scored) sh += 1
        } else {
            if (ka >= MAX_KICKS) return false
            ka += 1
            if (scored) sa += 1
        }
        kicks.add((if (home) 0 else TEAM_AWAY_BIT) or (if (scored) SCORED_BIT else 0))
        return true
    }

    /** Removes the most recent Kick of either team; false if none (Req 5.5, 5.6). */
    fun undo(): Boolean {
        if (kicks.isEmpty()) return false
        val last = kicks.removeAt(kicks.size - 1)
        val scored = (last and SCORED_BIT) != 0
        if ((last and TEAM_AWAY_BIT) == 0) {
            kh -= 1
            if (scored) sh -= 1
        } else {
            ka -= 1
            if (scored) sa -= 1
        }
        return true
    }

    /** Kicks taken by the team. */
    fun kicks(home: Boolean): Int = if (home) kh else ka

    /** Scored Kicks of the team. */
    fun score(home: Boolean): Int = if (home) sh else sa

    /** All Kicks of both teams. */
    fun size(): Int = kicks.size

    /** One Kick in the order taken (Match_Record builder input, task 4.4). */
    data class Kick(val home: Boolean, val scored: Boolean)

    /** Every Kick of both teams in the order taken. */
    fun kicksInOrder(): List<Kick> =
        kicks.map { Kick(home = (it and TEAM_AWAY_BIT) == 0, scored = (it and SCORED_BIT) != 0) }

    /** i-th Kick of the team (0-based): true scored, false missed or absent. */
    fun kickAt(home: Boolean, i: Int): Boolean {
        val team = if (home) 0 else TEAM_AWAY_BIT
        var seen = 0
        for (e in kicks) {
            if ((e and TEAM_AWAY_BIT) == team) {
                if (seen == i) return (e and SCORED_BIT) != 0
                seen += 1
            }
        }
        return false
    }

    /**
     * Decided (Req 6.8): within the first 5 Kicks per team, once the other side cannot catch
     * up with its remaining Kicks; after that (sudden death) once both took the same number
     * and the scores differ.
     */
    fun isDecided(): Boolean {
        if (kh <= 5 && ka <= 5) {
            return sh > sa + (5 - ka) || sa > sh + (5 - kh)
        }
        return kh == ka && sh != sa
    }

    /** HOME or AWAY when decided, NONE otherwise. */
    fun winner(): Winner {
        if (!isDecided()) return Winner.NONE
        return if (sh > sa) Winner.HOME else Winner.AWAY
    }
}
