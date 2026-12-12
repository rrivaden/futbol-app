package futbol.core.live

import futbol.core.MatchController
import futbol.core.MatchState

/**
 * When to send a Live_Status (design "Live match view", Scheduling; Requirements 19.1, 19.2).
 * Pure; the watch calls [onLease] for each `open`/`close` message and [poll] after every accepted
 * intent and on every tick.
 *
 * - A lease is valid while `now - lastOpen < 30 000` and no `close` came after the last `open`.
 *   An `open` while no lease is valid starts a new lease; one while it is valid extends it.
 * - [poll] returns the `seq` to send, or null. It sends when a Match is in progress (state not
 *   PreMatch), the lease is valid, and nothing was sent under this lease yet, or an immediate
 *   event happened since the last send, or `now - lastSend >= 10 000`.
 * - Immediate events compare [Snapshot]s with the one of the last send: home or away score, the
 *   On pitch flag, the Period or whether it is open (PLAYING or PAUSED), the Shootout Kick count,
 *   or the state becoming SUMMARY.
 * - `seq` counts from 1 and never resets within one scheduler.
 */
class LiveScheduler {
    data class Snapshot(
        val state: MatchState.Id,
        val home: Int?,
        val away: Int?,
        val onPitch: Boolean,
        val period: Int,
        val periodOpen: Boolean,
        val kicks: Int,
    ) {
        companion object {
            fun of(c: MatchController): Snapshot {
                val st = c.getState()
                return Snapshot(
                    state = st,
                    home = c.homeScore(),
                    away = c.awayScore(),
                    onPitch = st != MatchState.Id.PAUSED,
                    period = c.getPeriod(),
                    periodOpen = st == MatchState.Id.PLAYING || st == MatchState.Id.PAUSED,
                    kicks = c.shootoutKicks().size,
                )
            }
        }
    }

    companion object {
        const val LEASE_MS = 30_000L
        const val CADENCE_MS = 10_000L
    }

    private var lastOpenMs: Long? = null
    private var closed = false
    private var sentUnderLease = false
    private var lastSendMs = 0L
    private var lastSent: Snapshot? = null
    private var seq = 0L

    fun leaseValid(nowMs: Long): Boolean {
        val t = lastOpenMs ?: return false
        return !closed && nowMs - t < LEASE_MS
    }

    fun onLease(open: Boolean, nowMs: Long) {
        if (!open) {
            closed = true
            return
        }
        if (!leaseValid(nowMs)) sentUnderLease = false
        lastOpenMs = nowMs
        closed = false
    }

    fun poll(snap: Snapshot, nowMs: Long): Long? {
        if (snap.state == MatchState.Id.PRE_MATCH || !leaseValid(nowMs)) return null
        val last = lastSent
        val send = !sentUnderLease || last == null || immediate(last, snap) || nowMs - lastSendMs >= CADENCE_MS
        if (!send) return null
        sentUnderLease = true
        lastSendMs = nowMs
        lastSent = snap
        seq++
        return seq
    }

    private fun immediate(a: Snapshot, b: Snapshot): Boolean =
        a.home != b.home || a.away != b.away || a.onPitch != b.onPitch || a.period != b.period ||
            a.periodOpen != b.periodOpen || a.kicks != b.kicks ||
            (b.state == MatchState.Id.SUMMARY && a.state != MatchState.Id.SUMMARY)
}
