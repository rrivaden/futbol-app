package futbol.core.settings

// Feature: multi-platform-watch-apps, Property 9: Settings_Push round-trip
//
// For any partial map of valid settings values and any seq, decode(encode(push)) equals the push,
// and the same holds for any full report.
// **Validates: Requirements 18.7**
import futbol.core.settings.SettingsPushCodec.Decoded
import futbol.core.testfakes.Prng
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SettingsPushRoundTripPropertyTest {
    private companion object {
        const val SEED_BASE = 96000
        const val ITERATIONS = 300
    }

    @Test
    fun pushAndReportRoundTrip() {
        var empty = 0
        var full = 0
        for (i in 0 until ITERATIONS) {
            val seed = SEED_BASE + i
            val rng = Prng(seed)
            // The first two iterations pin the empty and the full push.
            val v = when (i) {
                0 -> emptyMap()
                1 -> SettingsPushGen.KEYS.associateWith { SettingsPushGen.valid(rng, it) }
                else -> SettingsPushGen.values(rng, invalid = false)
            }
            val p = SettingsPush(SettingsPushGen.seq(rng), v)
            if (p.values.isEmpty()) empty++
            if (p.values.size == SettingsPushGen.KEYS.size) full++
            val bytes = SettingsPushCodec.encodePush(p)
            assertTrue(bytes.size <= SettingsPushCodec.MAX_BYTES, "seed=$seed step=push size ${bytes.size}")
            assertEquals(Decoded.Ok(p), SettingsPushCodec.decodePush(bytes), "seed=$seed step=push ${String(bytes)}")

            val values = LinkedHashMap<String, Any?>()
            for (k in SettingsPushCodec.REPORT_KEYS) values[k] = if (k == "numPeriods") 2 else SettingsPushGen.valid(rng, k)
            val r = SettingsReport(SettingsPushGen.seq(rng), values)
            val rb = SettingsPushCodec.encodeReport(r)
            assertEquals(Decoded.Ok(r), SettingsPushCodec.decodeReport(rb), "seed=$seed step=report ${String(rb)}")
        }
        assertTrue(empty > 0 && full > 0, "generator coverage: empty=$empty full=$full")
    }
}
