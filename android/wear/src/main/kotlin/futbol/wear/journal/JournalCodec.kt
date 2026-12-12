package futbol.wear.journal

import futbol.core.MetricsSnapshot
import futbol.core.PeriodStats
import futbol.core.PeriodStatsAccumulator
import futbol.core.journal.JournalEntry
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** A journal line that does not decode; [pointer] is the JSON pointer of the offending value. */
class JournalCodecException(val pointer: String, msg: String) : Exception("journal $pointer: $msg")

/**
 * One `journal.jsonl` line per [JournalEntry] (design "Match_Journal and recovery", phase 5 plan
 * §1 row 5.9). Same wire keys as the Apple `JournalCodec`: `t`, `do` (the entry's `op`), `args`,
 * `m`, `stats` (with the Period accumulators in `stats.samples`), `settings`, `epochMs`. Null
 * values and empty `args` are omitted; a non-finite Double is written as absent (JSON has no NaN).
 *
 * `m` holds the metric values only: `gps` and `hrSensorOk` are not journaled (replay never reads
 * them) and decode as `NONE`/null. Decoding is strict: an unknown key, a `do` outside
 * [JOURNAL_DO], a missing `t`/`do` or a wrong type throws [JournalCodecException], so
 * `FileJournal.readAll()` reports the journal as unreadable and the Core discards it.
 */
object JournalCodec {
    /** The `do` names the Core journals. */
    val JOURNAL_DO: Set<String> = setOf(
        "button", "resumeTap", "stopTap", "endHalfConfirmed", "endMatchConfirmed", "fullTimeEndMatch",
        "extraTime", "penalties", "kick", "undoKick", "endShootoutConfirmed", "summaryDone", "resume",
        "goal", "undoGoal", "lock", "setting", "recorderLost",
    )

    private val ENTRY_KEYS = setOf("t", "do", "args", "m", "stats", "settings", "epochMs")
    private val ARGS_KEYS = setOf("home", "scored", "on", "key", "value", "elapsedMs")
    private val METRICS_KEYS = setOf(
        "elapsedTimeMs", "timerTimeMs", "distanceM", "hr", "avgHr", "maxHr", "speedMps", "maxSpeedMps", "calories",
    )
    private val STATS_KEYS = setOf(
        "period", "durationMs", "stoppageMs", "playingMs", "sidelineMs", "distanceM", "avgHr", "maxHr",
        "maxSpeedMps", "samples",
    )
    private val SAMPLES_KEYS = setOf("hrSum", "hrCount", "maxHr", "maxSpeedMps")
    private val SETTINGS_KEYS = setOf("halfLen", "numPeriods", "position", "etLen", "scoreOn", "clockDown", "knockout", "maxHr")

    // ---- encode ---------------------------------------------------------------------------

    /** One JSON line, no newline inside. */
    fun encode(e: JournalEntry): String {
        val o = LinkedHashMap<String, JsonElement>()
        o["t"] = JsonPrimitive(e.t)
        o["do"] = JsonPrimitive(e.op)
        if (e.args.isNotEmpty()) o["args"] = e.args
        e.m?.let { o["m"] = metrics(it) }
        e.stats?.let { o["stats"] = stats(it, e.samples) }
        e.settings?.let { o["settings"] = it }
        e.epochMs?.let { o["epochMs"] = JsonPrimitive(it) }
        return JsonObject(o).toString()
    }

    private fun MutableMap<String, JsonElement>.put(k: String, v: Long?) { if (v != null) this[k] = JsonPrimitive(v) }
    private fun MutableMap<String, JsonElement>.put(k: String, v: Int?) { if (v != null) this[k] = JsonPrimitive(v) }
    private fun MutableMap<String, JsonElement>.put(k: String, v: Double?) { if (v != null && v.isFinite()) this[k] = JsonPrimitive(v) }

    private fun metrics(m: MetricsSnapshot): JsonObject {
        val o = LinkedHashMap<String, JsonElement>()
        o.put("elapsedTimeMs", m.elapsedTimeMs)
        o.put("timerTimeMs", m.timerTimeMs)
        o.put("distanceM", m.distanceM)
        o.put("hr", m.hr)
        o.put("avgHr", m.avgHr)
        o.put("maxHr", m.maxHr)
        o.put("speedMps", m.speedMps)
        o.put("maxSpeedMps", m.maxSpeedMps)
        o.put("calories", m.calories)
        return JsonObject(o)
    }

    private fun stats(s: PeriodStats, samples: PeriodStatsAccumulator.Samples?): JsonObject {
        val o = LinkedHashMap<String, JsonElement>()
        o.put("period", s.period)
        o.put("durationMs", s.durationMs)
        o.put("stoppageMs", s.stoppageMs)
        o.put("playingMs", s.playingMs)
        o.put("sidelineMs", s.sidelineMs)
        o.put("distanceM", s.distanceM)
        o.put("avgHr", s.avgHr)
        o.put("maxHr", s.maxHr)
        o.put("maxSpeedMps", s.maxSpeedMps)
        if (samples != null) {
            val p = LinkedHashMap<String, JsonElement>()
            p.put("hrSum", samples.hrSum)
            p.put("hrCount", samples.hrCount)
            p.put("maxHr", samples.maxHr)
            p.put("maxSpeedMps", samples.maxSpeedMps)
            o["samples"] = JsonObject(p)
        }
        return JsonObject(o)
    }

    // ---- decode ---------------------------------------------------------------------------

    /** Reads one line written by [encode]; throws [JournalCodecException] on anything else. */
    fun decode(line: String): JournalEntry {
        val root = try {
            Json.parseToJsonElement(line)
        } catch (e: Exception) {
            throw JournalCodecException("", "not JSON: ${e.message?.take(80)}")
        }
        val o = obj(root, "")
        keys(o, ENTRY_KEYS, "")
        val op = str(o["do"], "/do") ?: throw JournalCodecException("/do", "missing key do")
        if (op !in JOURNAL_DO) throw JournalCodecException("/do", "unknown do $op")
        val t = long(o["t"], "/t") ?: throw JournalCodecException("/t", "missing key t")
        val args = o["args"]?.takeUnless { it is JsonNull }?.let { a ->
            obj(a, "/args").also { keys(it, ARGS_KEYS, "/args") }
        } ?: JournalEntry.EMPTY_ARGS
        val m = o["m"]?.takeUnless { it is JsonNull }?.let { decodeMetrics(obj(it, "/m")) }
        var stats: PeriodStats? = null
        var samples: PeriodStatsAccumulator.Samples? = null
        o["stats"]?.takeUnless { it is JsonNull }?.let {
            val s = obj(it, "/stats")
            keys(s, STATS_KEYS, "/stats")
            stats = PeriodStats(
                period = int(s["period"], "/stats/period") ?: throw JournalCodecException("/stats/period", "missing key period"),
                durationMs = long(s["durationMs"], "/stats/durationMs") ?: 0L,
                stoppageMs = long(s["stoppageMs"], "/stats/stoppageMs") ?: 0L,
                playingMs = long(s["playingMs"], "/stats/playingMs") ?: 0L,
                sidelineMs = long(s["sidelineMs"], "/stats/sidelineMs") ?: 0L,
                distanceM = dbl(s["distanceM"], "/stats/distanceM"),
                avgHr = int(s["avgHr"], "/stats/avgHr"),
                maxHr = int(s["maxHr"], "/stats/maxHr"),
                maxSpeedMps = dbl(s["maxSpeedMps"], "/stats/maxSpeedMps"),
            )
            samples = s["samples"]?.takeUnless { x -> x is JsonNull }?.let { x ->
                val p = obj(x, "/stats/samples")
                keys(p, SAMPLES_KEYS, "/stats/samples")
                PeriodStatsAccumulator.Samples(
                    hrSum = long(p["hrSum"], "/stats/samples/hrSum") ?: throw JournalCodecException("/stats/samples/hrSum", "missing key hrSum"),
                    hrCount = int(p["hrCount"], "/stats/samples/hrCount") ?: throw JournalCodecException("/stats/samples/hrCount", "missing key hrCount"),
                    maxHr = int(p["maxHr"], "/stats/samples/maxHr"),
                    maxSpeedMps = dbl(p["maxSpeedMps"], "/stats/samples/maxSpeedMps"),
                )
            }
        }
        val settings = o["settings"]?.takeUnless { it is JsonNull }?.let { s ->
            obj(s, "/settings").also { keys(it, SETTINGS_KEYS, "/settings") }
        }
        val epochMs = long(o["epochMs"], "/epochMs")
        return JournalEntry(t, op, args, m, stats, settings, epochMs, samples)
    }

    private fun decodeMetrics(o: JsonObject): MetricsSnapshot {
        keys(o, METRICS_KEYS, "/m")
        return MetricsSnapshot(
            timerTimeMs = long(o["timerTimeMs"], "/m/timerTimeMs"),
            elapsedTimeMs = long(o["elapsedTimeMs"], "/m/elapsedTimeMs"),
            distanceM = dbl(o["distanceM"], "/m/distanceM"),
            hr = int(o["hr"], "/m/hr"),
            avgHr = int(o["avgHr"], "/m/avgHr"),
            maxHr = int(o["maxHr"], "/m/maxHr"),
            speedMps = dbl(o["speedMps"], "/m/speedMps"),
            maxSpeedMps = dbl(o["maxSpeedMps"], "/m/maxSpeedMps"),
            calories = int(o["calories"], "/m/calories"),
        )
    }

    private fun obj(e: JsonElement, p: String): JsonObject = e as? JsonObject ?: throw JournalCodecException(p, "expected an object")

    private fun keys(o: JsonObject, allowed: Set<String>, p: String) {
        for (k in o.keys) if (k !in allowed) throw JournalCodecException("$p/$k", "unknown key $k")
    }

    private fun prim(e: JsonElement?, p: String): JsonPrimitive? {
        if (e == null || e is JsonNull) return null
        val v = e as? JsonPrimitive ?: throw JournalCodecException(p, "expected a value")
        return v
    }

    private fun str(e: JsonElement?, p: String): String? {
        val v = prim(e, p) ?: return null
        if (!v.isString) throw JournalCodecException(p, "expected a string")
        return v.content
    }

    private fun long(e: JsonElement?, p: String): Long? {
        val v = prim(e, p) ?: return null
        if (v.isString || v.booleanOrNull != null) throw JournalCodecException(p, "expected an integer")
        return v.longOrNull ?: throw JournalCodecException(p, "expected an integer")
    }

    private fun int(e: JsonElement?, p: String): Int? {
        val l = long(e, p) ?: return null
        if (l < Int.MIN_VALUE || l > Int.MAX_VALUE) throw JournalCodecException(p, "integer out of range")
        return l.toInt()
    }

    private fun dbl(e: JsonElement?, p: String): Double? {
        val v = prim(e, p) ?: return null
        if (v.isString || v.booleanOrNull != null) throw JournalCodecException(p, "expected a number")
        return v.doubleOrNull ?: throw JournalCodecException(p, "expected a number")
    }
}
