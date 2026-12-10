package futbol.core.present

import futbol.core.MatchController
import futbol.core.Shootout
import futbol.core.Strings

/**
 * Shootout screen (design "Presenters"; garmin/source/ui/ShootoutView.mc onUpdate 167-207,
 * `_drawMatchScore` 211-226, `_drawShootoutScore` 244-262, `_drawMarks` 266-305). Tap areas:
 * top-left scored Home, top-right scored Away, bottom-left missed Home, bottom-right missed Away;
 * each quadrant shows the team label with a tick (scored) or cross (missed).
 */
data class ShootoutModel(
    /** PENALTIES. */
    val title: String,
    /** Match score "2-2", null when score tracking is off. */
    val matchScoreText: String?,
    /** Home, Away (quadrant labels). */
    val homeLabel: String,
    val awayLabel: String,
    /** Shootout Score digits, "0" before the first Kick. */
    val homeScoreText: String,
    val awayScoreText: String,
    val home: Marks,
    val away: Marks,
    val decided: Boolean,
    val locked: Boolean,
) {
    /** The team's last [SHOWN] Kicks, oldest first (true = scored), and "+k" for k hidden older Kicks. */
    data class Marks(val kicks: List<Boolean>, val hidden: Int, val hiddenText: String?)

    companion object {
        /** Kick marks shown per team. */
        const val SHOWN = 5

        fun build(c: MatchController): ShootoutModel {
            val sh = c.shootout()
            return ShootoutModel(
                title = Strings.text("PenaltiesTitle"),
                matchScoreText = if (c.scoreEnabled()) Labels.scorePair(c.homeScore(), c.awayScore()) else null,
                homeLabel = Strings.text("Home"),
                awayLabel = Strings.text("Away"),
                homeScoreText = (sh?.score(true) ?: 0).toString(),
                awayScoreText = (sh?.score(false) ?: 0).toString(),
                home = marks(sh, true),
                away = marks(sh, false),
                decided = sh?.isDecided() == true,
                locked = c.isLocked(),
            )
        }

        private fun marks(sh: Shootout?, home: Boolean): Marks {
            val n = sh?.kicks(home) ?: 0
            if (sh == null || n == 0) return Marks(emptyList(), 0, null)
            val shown = if (n > SHOWN) SHOWN else n
            val older = n - shown
            return Marks((0 until shown).map { sh.kickAt(home, older + it) }, older, if (older > 0) "+$older" else null)
        }
    }
}
