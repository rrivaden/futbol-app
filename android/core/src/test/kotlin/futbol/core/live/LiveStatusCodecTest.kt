package futbol.core.live

import futbol.core.MatchState
import futbol.core.live.LiveStatusCodec.Decoded
import kotlin.test.Test
import kotlin.test.assertEquals

/** LiveStatusCodec rules and round trip (task 6.23; design "Validation rules" row Live_Status). */
class LiveStatusCodecTest {
    private val example = LiveStatus(42, MatchState.Id.PLAYING, 2, 1520000, true, true, 2700000, 0, 1, 0, 2610000, true, 5230.0, 152)

    private fun rule(json: String): String? = (LiveStatusCodec.decode(json.toByteArray()) as? Decoded.Rejected)?.rule

    private fun with(key: String, value: String?): String {
        val m = LinkedHashMap<String, String>()
        val base = String(LiveStatusCodec.encode(example)).removePrefix("{").removeSuffix("}")
        for (part in base.split(",")) {
            val (k, v) = part.split(":", limit = 2)
            m[k.trim('"')] = v
        }
        if (value == null) m.remove(key) else m[key] = value
        return m.entries.joinToString(",", "{", "}") { "\"${it.key}\":${it.value}" }
    }

    @Test
    fun encodesDesignExample() {
        assertEquals(
            """{"schema":1,"seq":42,"state":"PLAYING","period":2,"clockMs":1520000,"clockRunning":true,"countDown":true,"periodLengthMs":2700000,"stoppageMs":0,"home":1,"away":0,"playingMs":2610000,"onPitch":true,"distanceM":5230.0,"hr":152}""",
            String(LiveStatusCodec.encode(example)),
        )
        val off = example.copy(home = null, away = null, distanceM = null, hr = null)
        assertEquals(
            """{"schema":1,"seq":42,"state":"PLAYING","period":2,"clockMs":1520000,"clockRunning":true,"countDown":true,"periodLengthMs":2700000,"stoppageMs":0,"playingMs":2610000,"onPitch":true,"distanceM":null,"hr":null}""",
            String(LiveStatusCodec.encode(off)),
        )
        assertEquals(Decoded.Ok(example), LiveStatusCodec.decode(LiveStatusCodec.encode(example)))
        assertEquals(Decoded.Ok(off), LiveStatusCodec.decode(LiveStatusCodec.encode(off)))
    }

    @Test
    fun scoreNullCountsAsAbsentAndUnknownKeysIgnored() {
        assertEquals(Decoded.Ok(example.copy(home = null, away = null)), LiveStatusCodec.decode(with("home", "null").let { it.replace("\"away\":0", "\"away\":null") }.toByteArray()))
        assertEquals(Decoded.Ok(example), LiveStatusCodec.decode(with("extra", "[1]").toByteArray()))
    }

    @Test
    fun eachRule() {
        assertEquals("size", rule(with("pad", "\"" + "x".repeat(4096) + "\"")))
        assertEquals("utf8", (LiveStatusCodec.decode(byteArrayOf(0x7B, 0xFF.toByte(), 0x7D)) as Decoded.Rejected).rule)
        assertEquals("json", rule("{"))
        assertEquals("json", rule("42"))
        val cases = listOf(
            "schema" to null, "schema" to "2",
            "seq" to "-1", "seq" to "1.0", "seq" to null,
            "state" to "\"PLAYIN\"", "state" to "3",
            "period" to "0", "period" to "5",
            "clockMs" to "-1", "clockMs" to "21600001",
            "clockRunning" to "\"true\"", "countDown" to null,
            "periodLengthMs" to "59999", "periodLengthMs" to "3600001",
            "stoppageMs" to "1520001", "stoppageMs" to "-1",
            "playingMs" to "21600001", "onPitch" to "1",
            "distanceM" to "-0.5", "distanceM" to "50000.1", "distanceM" to null, "distanceM" to "\"1\"",
            "hr" to "19", "hr" to "251", "hr" to "150.5", "hr" to null,
        )
        for ((k, v) in cases) assertEquals(k, rule(with(k, v)), "$k = $v")
        assertEquals("score", rule(with("home", null)))
        assertEquals("score", rule(with("away", "256")))
        assertEquals("score", rule(with("home", "-1")))
        // Limits are inclusive.
        val edge = example.copy(clockMs = 21600000, stoppageMs = 21600000, periodLengthMs = 60000, playingMs = 21600000,
            home = 255, away = 0, distanceM = 50000.0, hr = 20, period = 4, seq = 0)
        assertEquals(Decoded.Ok(edge), LiveStatusCodec.decode(LiveStatusCodec.encode(edge)))
    }
}
