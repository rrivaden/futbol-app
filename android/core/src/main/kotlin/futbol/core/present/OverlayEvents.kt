package futbol.core.present

import futbol.core.MatchController
import futbol.core.Periods
import futbol.core.Shootout

/**
 * One-shot overlay events (design "Presenters", Parity F5, F16, F26; Property 7), derived from
 * the controller's never-reset counters as Garmin `Toast.halfTimeIfDue` / `Toast.decidedIfDue`
 * do: the last value seen is kept here, and [poll] returns an event only when a counter moved.
 * An overlay never changes Match state; the watch UI shows the events with its own timer.
 *
 * - End-of-half banner: once per `alertCount()` change, only if the Match Clock is still at or
 *   past the Period Length (an alert whose half was ended meanwhile is recorded and dropped).
 * - Decided banner: once per `decidedCount()` change, only if the Shootout is still Decided.
 * - Recorder-lost toast ("Recording ended by the watch", Requirement 4.9): once per
 *   `lostCount()` change, unconditionally (the end reason stays LOST until Save or Discard).
 * - While [deferredPending] (a confirmed End half or End shootout waits for its deferred view
 *   switch) the counts stay unseen and nothing is returned, as Garmin's `isPending()` checks.
 *
 * Task 4.13 extends this with the GOAL flash and the other toasts.
 */
class OverlayEvents {
    sealed interface Event

    /** End-of-half banner: [textId] is HalfTimeBanner, FullTimeBanner, EtHalfTimeBanner or EndOfEtBanner. */
    data class EndOfHalfBanner(val endKind: Periods.EndKind, val textId: String, val periodLengthMs: Long) : Event

    /** Decided banner: [textId] is HomeWinsFormat or AwayWinsFormat, `$1$` = "[winnerScore]-[loserScore]". */
    data class DecidedBanner(val homeWins: Boolean, val textId: String, val winnerScore: Int, val loserScore: Int) : Event

    /** Recorder-lost toast; [textId] is RecorderLost. */
    data class RecorderLostToast(val textId: String = "RecorderLost") : Event
    private var seenAlerts = 0
    private var seenLost = 0
    private var seenDecided = 0

    /** Events due since the last call (end-of-half banner, decided banner, recorder-lost toast); empty when none. */
    fun poll(c: MatchController, deferredPending: Boolean = false): List<Event> {
        if (deferredPending) return emptyList()
        val out = ArrayList<Event>(2)
        val a = c.alertCount()
        if (a != seenAlerts) {
            seenAlerts = a
            val lenMs = c.periodLengthMs()
            if (c.clockMs() >= lenMs) {
                val kind = Periods.endKind(c.getPeriod(), c.numPeriods())
                out += EndOfHalfBanner(kind, endTextId(kind), lenMs)
            }
        }
        val d = c.decidedCount()
        if (d != seenDecided) {
            seenDecided = d
            val sh = c.shootout()
            if (sh != null && sh.isDecided()) {
                val home = sh.winner() == Shootout.Winner.HOME
                out += DecidedBanner(
                    home, if (home) "HomeWinsFormat" else "AwayWinsFormat", sh.score(home), sh.score(!home),
                )
            }
        }
        val l = c.lostCount()
        if (l != seenLost) {
            seenLost = l
            out += RecorderLostToast()
        }
        return out
    }

    companion object {
        /** Banner text id for [kind], as Garmin `Renderer.endText`. */
        fun endTextId(kind: Periods.EndKind): String = when (kind) {
            Periods.EndKind.END_HALF_TIME -> "HalfTimeBanner"
            Periods.EndKind.END_FULL_TIME -> "FullTimeBanner"
            Periods.EndKind.END_ET_HALF_TIME -> "EtHalfTimeBanner"
            Periods.EndKind.END_OF_ET -> "EndOfEtBanner"
        }
    }
}
