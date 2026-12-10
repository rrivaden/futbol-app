package futbol.core.record

import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Validation rules 1..41 of docs/match-record.md. The validator walks the parsed JSON tree,
 * checks the rules in number order and returns the stable name of the first that fails.
 * Unknown keys are ignored at every level, an optional key whose value is null counts as
 * absent, and a value of the wrong type fails the rule of that field.
 */
object MatchRecordValidator {
    const val MAX_BYTES = 4_194_304
    const val EPOCH_MIN = 1_577_836_800_000L
    const val EPOCH_MAX = 4_102_444_800_000L
    const val MAX_MATCH_MS = 21_600_000L
    const val MAX_ITEMS = 30_000
    const val MAX_KICKS_PER_TEAM = 30

    /** Stable rule names in number order (index 0 is rule 1). */
    val RULES: List<String> = listOf(
        "size", "json", "schema", "id", "app", "app-version", "start-epoch", "end-epoch",
        "end-after-start", "match-length", "end-reason", "end-reason-import", "import-id",
        "import-forbidden", "settings", "settings-et-len", "periods", "period-number",
        "period-duration", "period-stoppage", "period-split", "period-order", "totals",
        "stats-range", "stats-hr-order", "score", "score-presence", "shootout",
        "shootout-kicks-max", "shootout-kicks-required", "shootout-kicks-count", "route",
        "route-item", "route-lat-lon", "route-accuracy", "route-accuracy-null", "route-speed",
        "route-time", "hr", "hr-item", "hr-time",
    )

    val END_REASONS = setOf("STOPPED", "FINISHED", "ENDED_AT_HALFTIME", "ENDED_AT_SHOOTOUT", "LOST")
    private val APPS = setOf(MatchRecord.APP_WEAR, MatchRecord.APP_WATCHOS, MatchRecord.APP_GARMIN)
    private val UUID = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    sealed class Result {
        data class Valid(val tree: JsonObject) : Result()
        data class Invalid(val rule: String) : Result()
    }

    /** Rules 1..41 on raw bytes. */
    fun validateBytes(bytes: ByteArray): Result {
        if (bytes.size > MAX_BYTES) return Result.Invalid("size")
        val text = try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes)).toString()
        } catch (e: java.nio.charset.CharacterCodingException) {
            return Result.Invalid("json")
        }
        val tree = try {
            Json.parseToJsonElement(text)
        } catch (e: Exception) {
            return Result.Invalid("json")
        }
        if (tree !is JsonObject) return Result.Invalid("json")
        val rule = validateTree(tree)
        return if (rule == null) Result.Valid(tree) else Result.Invalid(rule)
    }

    /** Rules 3..41 on a parsed object; the first failing rule name, or null when valid. */
    fun validateTree(o: JsonObject): String? {
        // 3..8: identity and times.
        if (o["schema"].asLong() != 1L) return "schema"
        val id = o["id"].asStr()
        if (id == null || !UUID.matches(id)) return "id"
        val app = o["app"].asStr()
        if (app == null || app !in APPS) return "app"
        val watch = app != MatchRecord.APP_GARMIN
        val appVersion = o["appVersion"]
        if (!appVersion.absent()) {
            val s = appVersion.asStr() ?: return "app-version"
            if (s.isEmpty() || s.codePointCount(0, s.length) > 64) return "app-version"
        }
        val start = o["startEpochMs"].asLong()
        if (start == null || !inEpoch(start)) return "start-epoch"
        val end = o["endEpochMs"].asLong()
        if (end == null || !inEpoch(end)) return "end-epoch"
        if (end < start) return "end-after-start"
        if (end - start > MAX_MATCH_MS) return "match-length"
        // 11..14: endReason and import.
        val endReason = o["endReason"]
        if (endReason.absent()) {
            if (watch) return "end-reason"
        } else {
            val s = endReason.asStr()
            if (s == null || s !in END_REASONS) return "end-reason"
            if (!watch) return "end-reason-import"
        }
        val imp = o["import"]
        if (imp.absent()) {
            if (!watch) return "import-id"
        } else {
            val io = imp as? JsonObject ?: return "import-id"
            val f = io["fitActivityId"].asStr() ?: return "import-id"
            if (f.isEmpty() || f.codePointCount(0, f.length) > 100) return "import-id"
            if (watch) return "import-forbidden"
        }
        // 15..16: settings.
        val st = o["settings"] as? JsonObject ?: return "settings"
        val halfLen = st["halfLen"].asLong()
        val etLen = st["etLen"].asLong()
        val position = st["position"].asLong()
        if (halfLen == null || halfLen !in 1L..60L) return "settings"
        if (st["numPeriods"].asLong() != 2L) return "settings"
        if (etLen == null || etLen !in 1L..60L) return "settings"
        if (st["knockoutAtKickoff"].asBool() == null) return "settings"
        val scoreOn = st["scoreOn"].asBool() ?: return "settings"
        if (position == null || position !in 0L..4L) return "settings"
        if (etLen > halfLen) return "settings-et-len"
        // 17..22: periods.
        val pa = o["periods"] as? JsonArray ?: return "periods"
        if (pa.size !in 1..4) return "periods"
        val periods = ArrayList<JsonObject>(pa.size)
        for (e in pa) {
            val p = e as? JsonObject ?: return "periods"
            if (p["period"].asLong() == null) return "periods"
            for (k in listOf("kickoffEpochMs", "endEpochMs")) {
                val v = p[k].asLong()
                if (v == null || !inEpoch(v)) return "periods"
            }
            for (k in listOf("durationMs", "stoppageMs", "playingMs", "sidelineMs")) {
                val v = p[k].asLong()
                if (v == null || v < 0) return "periods"
            }
            periods.add(p)
        }
        fun l(p: JsonObject, k: String): Long = p[k].asLong()!!
        periods.forEachIndexed { i, p -> if (l(p, "period") != (i + 1).toLong()) return "period-number" }
        if (periods.any { l(it, "durationMs") > MAX_MATCH_MS }) return "period-duration"
        if (periods.any { l(it, "stoppageMs") > l(it, "durationMs") }) return "period-stoppage"
        if (periods.any { l(it, "playingMs") + l(it, "sidelineMs") > l(it, "durationMs") + 1000 }) return "period-split"
        var prevEnd: Long = start
        for (p in periods) {
            val k = l(p, "kickoffEpochMs")
            val e = l(p, "endEpochMs")
            if (k < prevEnd || e < k) return "period-order"
            prevEnd = e
        }
        if (prevEnd > end) return "period-order"
        // 23..25: totals and stats.
        val totals = o["totals"] as? JsonObject ?: return "totals"
        for (k in listOf("playingMs", "sidelineMs", "elapsedMs")) {
            val v = totals[k].asLong()
            if (v == null || v < 0) return "totals"
        }
        val statNodes = periods + totals
        for (n in statNodes) if (!statsInRange(n, n === totals)) return "stats-range"
        for (n in statNodes) {
            val a = n["avgHr"].asLong()
            val m = n["maxHr"].asLong()
            if (a != null && m != null && a > m) return "stats-hr-order"
        }
        // 26..27: score.
        val score = o["score"]
        if (!score.absent()) {
            val so = score as? JsonObject ?: return "score"
            for (k in listOf("home", "away")) {
                val v = so[k].asLong()
                if (v == null || v !in 0L..255L) return "score"
            }
        }
        if (score.absent() == scoreOn) return "score-presence"
        // 28..31: shootout.
        val sh = o["shootout"]
        if (!sh.absent()) {
            val so = sh as? JsonObject ?: return "shootout"
            val home = so["home"].asLong()
            val away = so["away"].asLong()
            if (home == null || home !in 0L..30L || away == null || away !in 0L..30L) return "shootout"
            val kn = so["kicks"]
            var kicks: List<Pair<Boolean, Boolean>>? = null
            if (!kn.absent()) {
                val ka = kn as? JsonArray ?: return "shootout"
                kicks = ka.map { k ->
                    val ko = k as? JsonObject ?: return "shootout"
                    val h = ko["home"].asBool() ?: return "shootout"
                    val s = ko["scored"].asBool() ?: return "shootout"
                    h to s
                }
            }
            if (kicks != null) {
                if (kicks.count { it.first } > MAX_KICKS_PER_TEAM || kicks.count { !it.first } > MAX_KICKS_PER_TEAM) {
                    return "shootout-kicks-max"
                }
            }
            if (watch && kicks == null) return "shootout-kicks-required"
            if (kicks != null) {
                val h = kicks.count { it.first && it.second }.toLong()
                val a = kicks.count { !it.first && it.second }.toLong()
                if (h != home || a != away) return "shootout-kicks-count"
            }
        }
        // 32..38: route.
        val route = o["route"] as? JsonArray ?: return "route"
        if (route.size > MAX_ITEMS) return "route"
        val items = ArrayList<JsonArray>(route.size)
        for (e in route) {
            val a = e as? JsonArray ?: return "route-item"
            if (a.size != 5) return "route-item"
            if (a[0].asLong() == null || a[1].asNum() == null || a[2].asNum() == null) return "route-item"
            if (!a[3].absent() && a[3].asNum() == null) return "route-item"
            if (!a[4].absent() && a[4].asNum() == null) return "route-item"
            items.add(a)
        }
        for (a in items) {
            if (a[1].asNum()!! !in -90.0..90.0 || a[2].asNum()!! !in -180.0..180.0) return "route-lat-lon"
        }
        for (a in items) {
            val acc = a[3].asNum()
            if (acc != null && acc !in 0.0..50.0) return "route-accuracy"
        }
        if (watch && items.any { it[3].absent() }) return "route-accuracy-null"
        for (a in items) {
            val sp = a[4].asNum()
            if (sp != null && sp !in 0.0..15.0) return "route-speed"
        }
        if (!timesOk(items.map { it[0].asLong()!! }, start, end)) return "route-time"
        // 39..41: hr.
        val hr = o["hr"] as? JsonArray ?: return "hr"
        if (hr.size > MAX_ITEMS) return "hr"
        val times = ArrayList<Long>(hr.size)
        for (e in hr) {
            val a = e as? JsonArray ?: return "hr-item"
            if (a.size != 2) return "hr-item"
            val t = a[0].asLong() ?: return "hr-item"
            val bpm = a[1].asLong() ?: return "hr-item"
            if (bpm !in 20L..250L) return "hr-item"
            times.add(t)
        }
        if (!timesOk(times, start, end)) return "hr-time"
        return null
    }

    private fun inEpoch(v: Long) = v in EPOCH_MIN..EPOCH_MAX

    private fun timesOk(times: List<Long>, start: Long, end: Long): Boolean {
        var prev = Long.MIN_VALUE
        for (t in times) {
            if (t < start || t > end || t < prev) return false
            prev = t
        }
        return true
    }

    private fun statsInRange(n: JsonObject, isTotals: Boolean): Boolean {
        fun numIn(k: String, lo: Double, hi: Double): Boolean {
            val e = n[k]
            if (e.absent()) return true
            val v = e.asNum() ?: return false
            return v in lo..hi
        }
        fun intIn(k: String, lo: Long, hi: Long): Boolean {
            val e = n[k]
            if (e.absent()) return true
            val v = e.asLong() ?: return false
            return v in lo..hi
        }
        if (!numIn("distanceM", 0.0, 50_000.0)) return false
        if (!intIn("avgHr", 20, 250) || !intIn("maxHr", 20, 250)) return false
        if (!numIn("maxSpeedMps", 0.0, 15.0)) return false
        if (isTotals && !numIn("calories", 0.0, 10_000.0)) return false
        return true
    }
}

internal fun JsonElement?.absent(): Boolean = this == null || this is JsonNull

/** A JSON number written without fraction or exponent that fits a Long, else null. */
internal fun JsonElement?.asLong(): Long? {
    val p = this as? JsonPrimitive ?: return null
    if (p is JsonNull || p.isString) return null
    return p.content.toLongOrNull()
}

/** Any finite JSON number, else null. */
internal fun JsonElement?.asNum(): Double? {
    val p = this as? JsonPrimitive ?: return null
    if (p is JsonNull || p.isString || p.content == "true" || p.content == "false") return null
    return p.content.toDoubleOrNull()?.takeIf { it.isFinite() }
}

internal fun JsonElement?.asBool(): Boolean? {
    val p = this as? JsonPrimitive ?: return null
    if (p is JsonNull || p.isString) return null
    return when (p.content) {
        "true" -> true
        "false" -> false
        else -> null
    }
}

internal fun JsonElement?.asStr(): String? {
    val p = this as? JsonPrimitive ?: return null
    if (p is JsonNull || !p.isString) return null
    return p.content
}
