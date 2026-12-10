package futbol.core.record

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

// Task 4.11: every file in shared/fixtures/match-record/ (top level). valid-* decodes, validates
// and re-encodes to an equivalent record; invalid-* is rejected with exactly its `_expectRule`.
// Every rule except the decoding rules `size` and `json` has a fixture.
class MatchRecordFixtureTest {
    private fun fixtures(): List<File> {
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        val dir = File(shared, "fixtures/match-record")
        val files = dir.listFiles { f -> f.isFile && f.name.endsWith(".json") }?.sortedBy { it.name }
            ?: fail("no fixture directory $dir")
        assertTrue(files.isNotEmpty(), "fixtures in $dir")
        return files
    }

    @Test
    fun everyFixtureIsValidOrInvalid() {
        for (f in fixtures()) {
            assertTrue(f.name.startsWith("valid-") || f.name.startsWith("invalid-"), "unexpected fixture ${f.name}")
        }
    }

    @Test
    fun validFixturesDecodeAndRoundTrip() {
        val valid = fixtures().filter { it.name.startsWith("valid-") }
        assertEquals(6, valid.size, "valid fixtures")
        for (f in valid) {
            val bytes = f.readBytes()
            val d = MatchRecordCodec.decode(bytes)
            val r = (d as? MatchRecordCodec.Decoded.Ok)?.record ?: fail("${f.name}: $d")
            val again = MatchRecordCodec.encode(r)
            val d2 = MatchRecordCodec.decode(again)
            assertEquals(MatchRecordCodec.Decoded.Ok(r), d2, "${f.name}: decode(encode(r)) == r")
            val expected = normalize(Json.parseToJsonElement(bytes.decodeToString()))
            val actual = normalize(Json.parseToJsonElement(again.decodeToString()))
            assertEquals(expected, actual, "${f.name}: re-encoded tree equals the fixture")
        }
    }

    @Test
    fun invalidFixturesRejectedWithTheirRule() {
        val invalid = fixtures().filter { it.name.startsWith("invalid-") }
        assertEquals(39, invalid.size, "invalid fixtures")
        val seen = HashSet<String>()
        for (f in invalid) {
            val bytes = f.readBytes()
            val expect = Json.parseToJsonElement(bytes.decodeToString()).jsonObject["_expectRule"]?.jsonPrimitive?.content
                ?: fail("${f.name}: no _expectRule")
            assertTrue(expect in MatchRecordValidator.RULES, "${f.name}: unknown rule $expect")
            assertEquals(MatchRecordCodec.Decoded.Rejected(expect), MatchRecordCodec.decode(bytes), f.name)
            assertEquals("invalid-$expect.json", f.name, "fixture named after its rule")
            seen.add(expect)
        }
        assertEquals(MatchRecordValidator.RULES.toSet() - setOf("size", "json"), seen, "rules covered by fixtures")
    }

    /** Drops `_` keys and null-valued object keys (null = absent); numbers compare as Double. */
    private fun normalize(e: JsonElement): Any? = when (e) {
        is JsonNull -> null
        is JsonObject -> e.filter { (k, v) -> !k.startsWith("_") && v !is JsonNull }.mapValues { normalize(it.value) }
        is JsonArray -> e.map { normalize(it) }
        is JsonPrimitive -> when {
            e.isString -> e.content
            e.content == "true" || e.content == "false" -> e.content.toBoolean()
            else -> e.content.toDouble()
        }
    }
}
