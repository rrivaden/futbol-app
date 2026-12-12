package futbol.core.settings

/**
 * Merge rules for Settings_Push (design "Settings editing from the phone").
 *
 * - [merge] with an [Edit] (phone): a Companion edit replaces an older pending value of the same key; `seq`
 *   becomes the edit's epoch ms.
 * - [merge] with a [SettingsPush] (watch): a newly received push is merged into the stored pending push. Keys are
 *   unioned; for a key in both, the push with the higher `seq` wins (the incoming one on a tie),
 *   and the result's `seq` is the higher of the two.
 * - [afterReport] (phone): a report whose `appliedSeq` is at least the pending `seq` completes
 *   the push (null); otherwise the pending push is kept.
 */
object SettingsPushMerge {
    data class Edit(val key: String, val value: Any?, val epochMs: Long)

    fun merge(pending: SettingsPush?, e: Edit): SettingsPush {
        val values = LinkedHashMap<String, Any?>(pending?.values ?: emptyMap())
        values[e.key] = e.value
        return SettingsPush(e.epochMs, values)
    }

    fun merge(pending: SettingsPush?, incoming: SettingsPush): SettingsPush {
        if (pending == null) return incoming
        val (older, newer) = if (pending.seq > incoming.seq) incoming to pending else pending to incoming
        val values = LinkedHashMap<String, Any?>(older.values)
        values.putAll(newer.values)
        return SettingsPush(maxOf(pending.seq, incoming.seq), values)
    }

    fun afterReport(pending: SettingsPush?, appliedSeq: Long): SettingsPush? =
        if (pending == null || appliedSeq >= pending.seq) null else pending
}
