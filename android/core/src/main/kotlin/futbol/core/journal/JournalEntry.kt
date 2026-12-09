package futbol.core.journal

import futbol.core.MetricsSnapshot
import kotlinx.serialization.json.JsonObject

/**
 * One Match_Journal entry (design "Match_Journal and recovery"): the intent `op` (the vector
 * `do` name) at monotonic time [t], its arguments with the vector argument names, and the
 * metrics snapshot read for it. Defined here only because [futbol.core.JournalPort] needs the
 * type; task 4.9 adds the Period-close `stats`, the kickoff `settings` and `epochMs`, and the
 * codec.
 */
data class JournalEntry(
    val t: Long,
    val op: String,
    val args: JsonObject = JsonObject(emptyMap()),
    val m: MetricsSnapshot? = null,
)
