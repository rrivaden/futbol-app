package futbol.core

/**
 * Period rules, ported from garmin/source/core/Periods.mc. p is the Period (1-based) and n is
 * Number of Periods (Regulation Periods). Periods n + 1 and n + 2 are the ET Halves.
 * Enum order is the Garmin declaration order.
 */
object Periods {
    /** Period kinds for names. */
    enum class Kind { HALF_1, HALF_2, PERIOD_N, ET_1, ET_2 }

    /** Break kinds (HalftimeView title and hint). */
    enum class BreakKind { BREAK_HALF_TIME, BREAK_ET, BREAK_ET_HALF_TIME, BREAK_FULL_TIME }

    /** End-of-half text kinds (banner and button prompt). */
    enum class EndKind { END_HALF_TIME, END_FULL_TIME, END_ET_HALF_TIME, END_OF_ET }

    /** True for an ET Half (p > n). */
    fun isEt(p: Int, n: Int): Boolean = p > n

    /** True for the last Regulation Period (p == n). */
    fun isLastRegulation(p: Int, n: Int): Boolean = p == n

    /** True for the 2nd ET Half (p == n + 2). */
    fun isLastEt(p: Int, n: Int): Boolean = p == n + 2

    /**
     * The one Period-naming function (Req 4.8): p == n+1 -> ET_1; p == n+2 -> ET_2;
     * n <= 2 and p == 1 -> HALF_1; n <= 2 and p == 2 -> HALF_2; otherwise PERIOD_N.
     */
    fun kind(p: Int, n: Int): Kind = when {
        p == n + 1 -> Kind.ET_1
        p == n + 2 -> Kind.ET_2
        n <= 2 && p == 1 -> Kind.HALF_1
        n <= 2 && p == 2 -> Kind.HALF_2
        else -> Kind.PERIOD_N
    }

    /** Compact label (Req 4.2): "1H"/"2H" (n <= 2), "P1".."P4" (n > 2), "ET1"/"ET2". */
    fun label(p: Int, n: Int): String = when (kind(p, n)) {
        Kind.ET_1 -> "ET1"
        Kind.ET_2 -> "ET2"
        else -> if (n <= 2) "${p}H" else "P$p"
    }

    /** Period Length in minutes (Req 2.5): ET Length for an ET Half, Half Length otherwise. */
    fun lengthMin(p: Int, n: Int, halfMin: Int, etMin: Int): Int = if (isEt(p, n)) etMin else halfMin

    /** p < n -> BREAK_HALF_TIME, p == n -> BREAK_ET, p >= n + 1 -> BREAK_ET_HALF_TIME. */
    fun breakKind(p: Int, n: Int): BreakKind = when {
        p < n -> BreakKind.BREAK_HALF_TIME
        p == n -> BreakKind.BREAK_ET
        else -> BreakKind.BREAK_ET_HALF_TIME
    }

    /** p < n -> END_HALF_TIME; p == n -> END_FULL_TIME; p == n+1 -> END_ET_HALF_TIME; else END_OF_ET. */
    fun endKind(p: Int, n: Int): EndKind = when {
        p < n -> EndKind.END_HALF_TIME
        p == n -> EndKind.END_FULL_TIME
        p == n + 1 -> EndKind.END_ET_HALF_TIME
        else -> EndKind.END_OF_ET
    }
}
