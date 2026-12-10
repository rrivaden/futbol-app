package futbol.core.journal

import futbol.core.MetricsSnapshot
import futbol.core.PeriodStats
import futbol.core.PeriodStatsAccumulator
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull

/**
 * One Match_Journal entry (design "Match_Journal and recovery"): the intent [op] (the vector
 * `do` name) at monotonic time [t], its arguments [args] with the vector argument names
 * (`home`, `scored`, `on`, `key`, `value`), and the metrics [m] the Core held after the intent
 * (the snapshot it read for it, so replay rebuilds the on-pitch odometer).
 *
 * The Period-close entry (`endHalfConfirmed`) adds [stats], the closed record, and [samples], the
 * Period's HR and speed accumulators (JSON: `stats.samples`, optional; older journals lack it and
 * a Period reopened from them restarts HR and speed at the recovery). The kickoff entry
 * (the first `button`) adds [settings] (vector setting keys: `halfLen`, `numPeriods`, `etLen`,
 * `knockout`, `scoreOn`, `position`, `clockDown`, `maxHr`) and [epochMs].
 */
data class JournalEntry(
    val t: Long,
    val op: String,
    val args: JsonObject = EMPTY_ARGS,
    val m: MetricsSnapshot? = null,
    val stats: PeriodStats? = null,
    val settings: JsonObject? = null,
    val epochMs: Long? = null,
    val samples: PeriodStatsAccumulator.Samples? = null,
) {
    companion object {
        val EMPTY_ARGS = JsonObject(emptyMap())

        /** A setting value as JSON: Int, Long, Boolean and String as primitives, anything else null. */
        fun valueToJson(v: Any?): JsonElement = when (v) {
            is Int -> JsonPrimitive(v)
            is Long -> JsonPrimitive(v)
            is Boolean -> JsonPrimitive(v)
            is String -> JsonPrimitive(v)
            else -> JsonNull
        }

        /** Inverse of [valueToJson]: integers that fit an Int become Int, larger ones Long. */
        fun valueFromJson(e: JsonElement?): Any? {
            if (e == null || e is JsonNull || e !is JsonPrimitive) return null
            if (e.isString) return e.content
            e.booleanOrNull?.let { return it }
            e.intOrNull?.let { return it }
            return e.longOrNull
        }
    }

    /** Boolean argument [name]; false when absent or not a Boolean. */
    fun argBool(name: String): Boolean {
        val p = args[name] as? JsonPrimitive ?: return false
        if (p.isString) return false
        return p.booleanOrNull ?: false
    }

    /** String argument [name]; null when absent or not a string. */
    fun argString(name: String): String? {
        val p = args[name] as? JsonPrimitive ?: return null
        return if (p.isString) p.content else null
    }
}
