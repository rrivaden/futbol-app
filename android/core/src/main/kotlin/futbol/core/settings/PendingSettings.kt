package futbol.core.settings

import futbol.core.Logger
import futbol.core.MatchState
import futbol.core.SettingsModel

/**
 * Watch-side decisions for Settings_Push (design "Settings editing from the phone", watch side).
 * The app's `SettingsInbox` stores [pending] and [appliedSeq] in app-private storage and sends
 * the report; this class decides what to keep and what to apply.
 *
 * - [onPush]: a push whose `seq` is at or below [appliedSeq] was already applied and is ignored;
 *   otherwise it is merged into the pending push ([SettingsPushMerge.merge]).
 * - [onWatchChange]: the user changed [key] on the watch, so the watch value wins: the key leaves
 *   the pending push, the other keys stay.
 * - [apply]: only in PreMatch with an empty Match_Journal (no Match in progress, Requirement
 *   18.5). Calls the `SettingsModel` setters in the order `halfLen`, `etLen`, `knockout`,
 *   `clockDown`, `position`, `scoreOn`, `maxHr` for the pending keys, so the ET cap rule sees the
 *   new Half Length. A value the model rejects is ignored with a W log naming the key
 *   (Requirement 18.4). Then [appliedSeq] becomes the push's `seq` and the pending push is cleared.
 */
class PendingSettings(
    private val log: Logger,
    private var pending: SettingsPush? = null,
    private var appliedSeq: Long = 0,
) {
    data class Applied(val appliedSeq: Long, val ignored: Set<String>, val report: SettingsReport)

    fun pending(): SettingsPush? = pending

    fun appliedSeq(): Long = appliedSeq

    /** True when the push was kept as pending, false when it was stale. */
    fun onPush(p: SettingsPush): Boolean {
        if (p.seq <= appliedSeq) {
            log.d(TAG, "push ignored: seq not above applied")
            return false
        }
        pending = SettingsPushMerge.merge(pending, p)
        return true
    }

    fun onWatchChange(key: String) {
        val p = pending ?: return
        if (key !in p.values) return
        pending = SettingsPush(p.seq, p.values - key)
    }

    /** Null (nothing changed) without a pending push or while a Match is in progress. */
    fun apply(model: SettingsModel, state: MatchState.Id, journalEmpty: Boolean): Applied? {
        val p = pending ?: return null
        if (state != MatchState.Id.PRE_MATCH || !journalEmpty) return null
        val ignored = LinkedHashSet<String>()
        for (key in SettingsPushCodec.PUSH_KEYS) {
            if (key !in p.values) continue
            val v = p.values[key]
            val ok = when (key) {
                "halfLen" -> model.setHalfLength(v)
                "etLen" -> model.setEtLength(v)
                "knockout" -> model.setKnockout(v)
                "clockDown" -> model.setClockDown(v)
                "position" -> model.setPosition(v)
                "scoreOn" -> model.setScoreEnabled(v)
                else -> model.setMaxHr(v)
            }
            if (!ok) {
                ignored += key
                log.w(TAG, "push value ignored: $key")
            }
        }
        appliedSeq = p.seq
        pending = null
        return Applied(appliedSeq, ignored, report(model, appliedSeq))
    }

    companion object {
        private const val TAG = "Settings"

        /** The full 8-key report of [model]. */
        fun report(model: SettingsModel, appliedSeq: Long): SettingsReport =
            SettingsReport(
                appliedSeq,
                linkedMapOf(
                    "halfLen" to model.halfLength(),
                    "numPeriods" to model.numPeriods(),
                    "etLen" to model.etLength(),
                    "knockout" to model.knockout(),
                    "clockDown" to model.clockDown(),
                    "position" to model.position(),
                    "scoreOn" to model.scoreEnabled(),
                    "maxHr" to model.maxHr(),
                ),
            )
    }
}
