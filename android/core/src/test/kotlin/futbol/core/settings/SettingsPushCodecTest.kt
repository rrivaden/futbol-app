package futbol.core.settings

import futbol.core.settings.SettingsPushCodec.Decoded
import futbol.core.testfakes.FakeLogger
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** SettingsPushCodec rules and value typing (task 6.21; design "Validation rules"). */
class SettingsPushCodecTest {
    private fun push(json: String, log: FakeLogger? = null) = SettingsPushCodec.decodePush(json.toByteArray(), log)
    private fun report(json: String) = SettingsPushCodec.decodeReport(json.toByteArray())
    private fun rule(d: Decoded<*>): String? = (d as? Decoded.Rejected)?.rule

    private val fullReport =
        """{"schema":1,"kind":"report","appliedSeq":5,"values":{"halfLen":40,"numPeriods":2,"etLen":15,"knockout":false,"clockDown":true,"position":3,"scoreOn":true,"maxHr":null}}"""

    @Test
    fun encodesInDesignKeyOrder() {
        val p = SettingsPush(1793000000000, linkedMapOf("maxHr" to 185, "halfLen" to 40))
        assertEquals(
            """{"schema":1,"kind":"push","seq":1793000000000,"values":{"halfLen":40,"maxHr":185}}""",
            String(SettingsPushCodec.encodePush(p)),
        )
        val r = SettingsReport(7, linkedMapOf("maxHr" to null, "halfLen" to 40, "numPeriods" to 2, "etLen" to 15,
            "knockout" to false, "clockDown" to true, "position" to 3, "scoreOn" to true))
        assertEquals(
            """{"schema":1,"kind":"report","appliedSeq":7,"values":{"halfLen":40,"numPeriods":2,"etLen":15,"knockout":false,"clockDown":true,"position":3,"scoreOn":true,"maxHr":null}}""",
            String(SettingsPushCodec.encodeReport(r)),
        )
    }

    @Test
    fun roundTrips() {
        val p = SettingsPush(42, mapOf("halfLen" to 40, "knockout" to true, "maxHr" to null))
        assertEquals(Decoded.Ok(p), SettingsPushCodec.decodePush(SettingsPushCodec.encodePush(p)))
        val d = report(fullReport) as Decoded.Ok
        assertEquals(Decoded.Ok(d.msg), SettingsPushCodec.decodeReport(SettingsPushCodec.encodeReport(d.msg)))
    }

    @Test
    fun keepsRawValueTypes() {
        val d = push("""{"schema":1,"kind":"push","seq":1,"values":{"halfLen":"30","etLen":40.5,"position":4294967296,"maxHr":1e2,"knockout":true,"scoreOn":null}}""")
        val v = (d as Decoded.Ok).msg.values
        assertEquals("30", v["halfLen"])
        assertEquals(40.5, v["etLen"])
        assertEquals(4294967296L, v["position"])
        assertEquals(100.0, v["maxHr"])
        assertEquals(true, v["knockout"])
        assertTrue("scoreOn" in v)
        assertNull(v["scoreOn"])
    }

    @Test
    fun dropsUnknownKeysWithDebugLog() {
        val log = FakeLogger()
        val d = push("""{"schema":1,"kind":"push","seq":1,"values":{"halfLen":40,"numPeriods":3,"remindOff":true}}""", log)
        assertEquals(mapOf<String, Any?>("halfLen" to 40), (d as Decoded.Ok).msg.values)
        assertEquals(listOf("D/Settings: push key ignored: numPeriods", "D/Settings: push key ignored: remindOff"), log.lines)
        // numPeriods is a report key.
        assertEquals(2, ((report(fullReport) as Decoded.Ok).msg.values["numPeriods"]))
    }

    @Test
    fun rulesInOrder() {
        val big = """{"schema":1,"kind":"push","seq":1,"values":{},"pad":"${"x".repeat(1000)}"}"""
        assertEquals("size", rule(push(big)))
        assertEquals("utf8", rule(SettingsPushCodec.decodePush(byteArrayOf(0x7B, 0xC3.toByte(), 0x28, 0x7D))))
        assertEquals("json", rule(push("""{"schema":1""")))
        assertEquals("json", rule(push("""[1]""")))
        assertEquals("schema", rule(push("""{"kind":"push","seq":1,"values":{}}""")))
        assertEquals("schema", rule(push("""{"schema":2,"kind":"push","seq":1,"values":{}}""")))
        assertEquals("schema", rule(push("""{"schema":1.0,"kind":"push","seq":1,"values":{}}""")))
        assertEquals("kind", rule(push("""{"schema":1,"kind":"report","seq":1,"values":{}}""")))
        assertEquals("kind", rule(report("""{"schema":1,"kind":"push","appliedSeq":1,"values":{}}""")))
        assertEquals("seq", rule(push("""{"schema":1,"kind":"push","seq":-1,"values":{}}""")))
        assertEquals("seq", rule(push("""{"schema":1,"kind":"push","seq":4102444800001,"values":{}}""")))
        assertEquals("seq", rule(push("""{"schema":1,"kind":"push","seq":"1","values":{}}""")))
        assertEquals("seq", rule(push("""{"schema":1,"kind":"push","appliedSeq":1,"values":{}}""")))
        assertEquals("appliedSeq", rule(report("""{"schema":1,"kind":"report","seq":1,"values":{}}""")))
        assertEquals("values", rule(push("""{"schema":1,"kind":"push","seq":1}""")))
        assertEquals("values", rule(push("""{"schema":1,"kind":"push","seq":1,"values":[]}""")))
        assertEquals("values", rule(push("""{"schema":1,"kind":"push","seq":1,"values":{"halfLen":[40]}}""")))
        assertEquals("values", rule(report(fullReport.replace(""","maxHr":null""", ""))))
        // Limits are inclusive.
        assertTrue(push("""{"schema":1,"kind":"push","seq":0,"values":{}}""") is Decoded.Ok)
        assertTrue(push("""{"schema":1,"kind":"push","seq":4102444800000,"values":{}}""") is Decoded.Ok)
        val exact = """{"schema":1,"kind":"push","seq":1,"values":{},"pad":""}"""
        val padded = exact.replace("\"pad\":\"\"", "\"pad\":\"" + "x".repeat(SettingsPushCodec.MAX_BYTES - exact.length) + "\"")
        assertEquals(SettingsPushCodec.MAX_BYTES, padded.length)
        assertTrue(push(padded) is Decoded.Ok)
    }
}
