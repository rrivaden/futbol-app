package futbol.core.record

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject

// The decoding rules `size` and `json` (no fixture, docs/match-record.md notes), plus the
// tolerance rules of the plan's review finding 4: unknown keys ignored, null = absent, a wrong
// type reports the rule of the field.
class MatchRecordValidatorTest {
    private fun fixtureText(name: String): String {
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        return File(shared, "fixtures/match-record/$name").readText()
    }

    private fun rule(text: String): String? =
        when (val r = MatchRecordValidator.validateBytes(text.toByteArray(Charsets.UTF_8))) {
            is MatchRecordValidator.Result.Valid -> null
            is MatchRecordValidator.Result.Invalid -> r.rule
        }

    private fun regulation(): JsonObject = Json.parseToJsonElement(fixtureText("valid-regulation.json")).jsonObject

    private fun JsonObject.with(key: String, v: JsonElement): JsonObject = JsonObject(this + (key to v))

    private fun JsonObject.withIn(obj: String, key: String, v: JsonElement): JsonObject =
        with(obj, JsonObject(this[obj]!!.jsonObject + (key to v)))

    /** A valid fixture padded with an unknown key to exactly [size] bytes. */
    private fun padded(size: Int): ByteArray {
        val base = fixtureText("valid-regulation.json").trimStart()
        check(base.startsWith("{"))
        val prefix = "{\"_pad\":\""
        val suffix = "\"," + base.substring(1)
        val n = size - prefix.length - suffix.toByteArray().size
        return (prefix + "x".repeat(n) + suffix).toByteArray(Charsets.UTF_8)
    }

    @Test
    fun ruleListHasFortyOneStableNames() {
        assertEquals(41, MatchRecordValidator.RULES.size)
        assertEquals(41, MatchRecordValidator.RULES.toSet().size)
        assertEquals("size", MatchRecordValidator.RULES[0])
        assertEquals("hr-time", MatchRecordValidator.RULES[40])
    }

    @Test
    fun sizeRule() {
        val atLimit = padded(MatchRecordValidator.MAX_BYTES)
        assertEquals(MatchRecordValidator.MAX_BYTES, atLimit.size)
        assertTrue(MatchRecordValidator.validateBytes(atLimit) is MatchRecordValidator.Result.Valid, "4 MiB is allowed")
        val over = padded(MatchRecordValidator.MAX_BYTES + 1)
        assertEquals(MatchRecordValidator.Result.Invalid("size"), MatchRecordValidator.validateBytes(over))
    }

    @Test
    fun jsonRule() {
        val text = fixtureText("valid-regulation.json")
        assertEquals("json", rule(text.substring(0, text.length / 2)), "truncated")
        assertEquals("json", rule("[1, 2]"), "not an object")
        assertEquals("json", rule(""), "empty")
        val bad = text.toByteArray().copyOf().also { it[it.indexOf('"'.code.toByte())] = 0xC3.toByte() }
        assertEquals(MatchRecordValidator.Result.Invalid("json"), MatchRecordValidator.validateBytes(bad), "bad UTF-8")
        // A JSON object that is not a record passes `json` and fails the first schema rule.
        assertEquals("schema", rule("{}"))
    }

    @Test
    fun unknownKeysIgnoredAtEveryLevel() {
        var o = regulation().with("futureKey", JsonPrimitive(7))
        o = o.withIn("settings", "futureSetting", JsonPrimitive("x"))
        o = o.withIn("totals", "futureTotal", JsonObject(emptyMap()))
        assertEquals(null, rule(o.toString()))
        val d = MatchRecordCodec.decode(o.toString().toByteArray())
        assertTrue(d is MatchRecordCodec.Decoded.Ok, "decodes: $d")
    }

    @Test
    fun nullOptionalKeyIsAbsent() {
        val o = regulation()
        val scoreOn = o["settings"]!!.jsonObject["scoreOn"].toString() == "true"
        var n = o.with("appVersion", JsonNull).with("import", JsonNull).with("shootout", JsonNull)
            .withIn("totals", "calories", JsonNull)
        if (!scoreOn) n = n.with("score", JsonNull)
        assertEquals(null, rule(n.toString()))
        val r = (MatchRecordCodec.decode(n.toString().toByteArray()) as MatchRecordCodec.Decoded.Ok).record
        assertEquals(null, r.appVersion)
        assertEquals(null, r.totals.calories)
        val enc = MatchRecordCodec.encodeToString(r)
        assertTrue(!enc.contains("\"appVersion\"") && !enc.contains("\"calories\""), "null keys omitted on encode")
        assertEquals(MatchRecordCodec.Decoded.Ok(r), MatchRecordCodec.decode(MatchRecordCodec.encode(r)))
        // A null required key is absent too.
        assertEquals("totals", rule(o.with("totals", JsonNull).toString()))
        assertEquals("end-reason", rule(o.with("endReason", JsonNull).toString()))
    }

    @Test
    fun wrongTypeReportsTheFieldRule() {
        val o = regulation()
        assertEquals("schema", rule(o.with("schema", JsonPrimitive("1")).toString()))
        assertEquals("schema", rule(o.with("schema", JsonPrimitive(1.5)).toString()))
        assertEquals("id", rule(o.with("id", JsonPrimitive(12)).toString()))
        assertEquals("start-epoch", rule(o.with("startEpochMs", JsonPrimitive("1741446000000")).toString()))
        assertEquals("settings", rule(o.withIn("settings", "halfLen", JsonPrimitive("45")).toString()))
        assertEquals("settings", rule(o.withIn("settings", "scoreOn", JsonPrimitive(1)).toString()))
        assertEquals("totals", rule(o.withIn("totals", "playingMs", JsonPrimitive(true)).toString()))
        assertEquals("stats-range", rule(o.withIn("totals", "avgHr", JsonPrimitive(150.5)).toString()))
        assertEquals("route", rule(o.with("route", JsonObject(emptyMap())).toString()))
        assertEquals("hr", rule(o.with("hr", JsonPrimitive("[]")).toString()))
    }

    @Test
    fun encodeKeyOrderIsStable() {
        val r = (MatchRecordCodec.decode(fixtureText("valid-knockout-et-shootout.json").toByteArray())
            as MatchRecordCodec.Decoded.Ok).record
        val keys = Json.parseToJsonElement(MatchRecordCodec.encodeToString(r)).jsonObject.keys.toList()
        assertEquals(
            listOf("schema", "id", "app", "appVersion", "startEpochMs", "endEpochMs", "endReason",
                "settings", "periods", "totals", "score", "shootout", "route", "hr"),
            keys,
        )
    }
}
