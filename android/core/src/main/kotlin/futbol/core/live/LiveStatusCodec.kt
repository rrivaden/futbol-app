package futbol.core.live

import futbol.core.MatchState
import futbol.core.live.LiveStatus.Companion.DISTANCE_MAX_M
import futbol.core.live.LiveStatus.Companion.HR_MAX
import futbol.core.live.LiveStatus.Companion.HR_MIN
import futbol.core.live.LiveStatus.Companion.MAX_MS
import futbol.core.live.LiveStatus.Companion.PERIOD_LENGTH_MAX_MS
import futbol.core.live.LiveStatus.Companion.PERIOD_LENGTH_MIN_MS
import futbol.core.live.LiveStatus.Companion.SCORE_MAX
import futbol.core.settings.decodeUtf8Strict
import futbol.core.settings.intLiteral
import futbol.core.settings.parseObject
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * UTF-8 JSON codec of [LiveStatus] (design "Live match view", "Validation rules" row
 * "Live_Status"). [encode] writes the design key order, omits `home` and `away` when null and
 * writes `distanceM` and `hr` null explicitly.
 *
 * [decode] checks these rules in order; the first that fails is the result: `size` (at most
 * [MAX_BYTES]), `utf8`, `json` (also a root that is not an object), `schema` (the integer 1),
 * `seq` (integer ≥ 0), `state` (a known MatchState name), `period` (1..4), `clockMs` (0..6 h),
 * `clockRunning`, `countDown` (Booleans), `periodLengthMs` (1..60 min), `stoppageMs`
 * (0..`clockMs`), `score` (`home` and `away` both absent or null, or both integers 0..255),
 * `playingMs` (0..6 h), `onPitch` (Boolean), `distanceM` (0..50 000 or null), `hr` (20..250 or
 * null). A missing or wrong-type field fails that field's rule; unknown keys are ignored.
 */
object LiveStatusCodec {
    const val MAX_BYTES = 4096

    sealed class Decoded {
        data class Ok(val status: LiveStatus) : Decoded()
        data class Rejected(val rule: String) : Decoded()
    }

    fun encode(s: LiveStatus): ByteArray {
        val m = LinkedHashMap<String, JsonElement>()
        m["schema"] = JsonPrimitive(LiveStatus.SCHEMA)
        m["seq"] = JsonPrimitive(s.seq)
        m["state"] = JsonPrimitive(s.state.name)
        m["period"] = JsonPrimitive(s.period)
        m["clockMs"] = JsonPrimitive(s.clockMs)
        m["clockRunning"] = JsonPrimitive(s.clockRunning)
        m["countDown"] = JsonPrimitive(s.countDown)
        m["periodLengthMs"] = JsonPrimitive(s.periodLengthMs)
        m["stoppageMs"] = JsonPrimitive(s.stoppageMs)
        if (s.home != null) m["home"] = JsonPrimitive(s.home)
        if (s.away != null) m["away"] = JsonPrimitive(s.away)
        m["playingMs"] = JsonPrimitive(s.playingMs)
        m["onPitch"] = JsonPrimitive(s.onPitch)
        m["distanceM"] = s.distanceM?.let { JsonPrimitive(it) } ?: JsonNull
        m["hr"] = s.hr?.let { JsonPrimitive(it) } ?: JsonNull
        return JsonObject(m).toString().toByteArray(Charsets.UTF_8)
    }

    private class Reject(val rule: String) : Exception(null, null, false, false)

    fun decode(bytes: ByteArray): Decoded {
        if (bytes.size > MAX_BYTES) return Decoded.Rejected("size")
        val text = decodeUtf8Strict(bytes) ?: return Decoded.Rejected("utf8")
        val o = parseObject(text) ?: return Decoded.Rejected("json")
        return try {
            Decoded.Ok(fields(o))
        } catch (r: Reject) {
            Decoded.Rejected(r.rule)
        }
    }

    private fun fields(o: JsonObject): LiveStatus {
        fun int(k: String, lo: Long, hi: Long, rule: String = k): Long {
            val v = intLiteral(o[k]) ?: throw Reject(rule)
            if (v < lo || v > hi) throw Reject(rule)
            return v
        }
        fun bool(k: String): Boolean {
            val p = o[k] as? JsonPrimitive
            if (p == null || p is JsonNull || p.isString) throw Reject(k)
            return when (p.content) {
                "true" -> true
                "false" -> false
                else -> throw Reject(k)
            }
        }
        fun absent(k: String) = o[k] == null || o[k] is JsonNull

        if (intLiteral(o["schema"]) != LiveStatus.SCHEMA.toLong()) throw Reject("schema")
        val seq = int("seq", 0, Long.MAX_VALUE)
        val stateEl = o["state"] as? JsonPrimitive
        val state = MatchState.Id.entries.firstOrNull { stateEl != null && stateEl.isString && it.name == stateEl.content }
            ?: throw Reject("state")
        val period = int("period", 1, 4).toInt()
        val clockMs = int("clockMs", 0, MAX_MS)
        val clockRunning = bool("clockRunning")
        val countDown = bool("countDown")
        val periodLengthMs = int("periodLengthMs", PERIOD_LENGTH_MIN_MS, PERIOD_LENGTH_MAX_MS)
        val stoppageMs = int("stoppageMs", 0, clockMs)
        var home: Int? = null
        var away: Int? = null
        if (!(absent("home") && absent("away"))) {
            home = int("home", 0, SCORE_MAX.toLong(), "score").toInt()
            away = int("away", 0, SCORE_MAX.toLong(), "score").toInt()
        }
        val playingMs = int("playingMs", 0, MAX_MS)
        val onPitch = bool("onPitch")
        if ("distanceM" !in o) throw Reject("distanceM")
        val distanceM = if (absent("distanceM")) null else {
            val p = o["distanceM"] as? JsonPrimitive
            val d = if (p == null || p.isString || p.content == "true" || p.content == "false") null else p.content.toDoubleOrNull()
            if (d == null || !d.isFinite() || d < 0.0 || d > DISTANCE_MAX_M) throw Reject("distanceM")
            d
        }
        if ("hr" !in o) throw Reject("hr")
        val hr = if (absent("hr")) null else int("hr", HR_MIN.toLong(), HR_MAX.toLong()).toInt()
        return LiveStatus(seq, state, period, clockMs, clockRunning, countDown, periodLengthMs, stoppageMs, home, away,
            playingMs, onPitch, distanceM, hr)
    }
}
