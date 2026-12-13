package futbol.phone
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
// Task 6.1, plan D3: PhoneSyncContract repeats the Wear contract (`:phone` cannot depend on
// `:wear`). Each value must appear as `const val NAME = value` in the Wear source, so a change on
// the Wear side fails the phone build.
class SyncContractTest {
    private fun assertConst(src: String, file: String, name: String, value: Any) {
        val lit = if (value is String) "\"" + value + "\"" else value.toString()
        val re = Regex("const val " + Regex.escape(name) + "\\s*=\\s*" + Regex.escape(lit) + "(\\s|$)")
        assertTrue("$file: const val $name = $lit", re.containsMatchIn(src))
    }
    @Test
    fun matchesWearSyncContract() {
        val f = Fixtures.wearFile("src/main/kotlin/futbol/wear/sync/DataLayerSync.kt")
        val src = f.readText()
        val c = PhoneSyncContract
        listOf(
            "MATCH_PREFIX" to c.MATCH_PREFIX, "ACK_PREFIX" to c.ACK_PREFIX, "REJECT_PREFIX" to c.REJECT_PREFIX,
            "CAPABILITY_PHONE" to c.CAPABILITY_PHONE, "KEY_RECORD" to c.KEY_RECORD, "KEY_SIZE" to c.KEY_SIZE,
            "KEY_SHA256" to c.KEY_SHA256, "KEY_SENT_AT" to c.KEY_SENT_AT,
            "MAX_PAYLOAD_BYTES" to c.MAX_PAYLOAD_BYTES, "MAX_REASON_CHARS" to c.MAX_REASON_CHARS,
        ).forEach { (n, v) -> assertConst(src, f.name, n, v) }
        // The Wear capability resource names the watch capability the phone looks for.
        assertTrue(Fixtures.wearFile("src/main/res/values/wear.xml").readText().contains("<item>${c.CAPABILITY_WATCH}</item>"))
    }
    /**
     * `WatchContract.kt` is created by task 6.29; until it is merged this test is skipped with that
     * reason. Then every settings and live value must appear in it (names may differ, values not).
     */
    @Test
    fun matchesWearWatchContract() {
        val f = Fixtures.wearFile("src/main/kotlin/futbol/wear/sync/WatchContract.kt")
        assumeTrue("WatchContract.kt not merged yet (task 6.29)", f.isFile)
        val src = f.readText()
        val c = PhoneSyncContract
        listOf(c.CAPABILITY_WATCH, c.SETTINGS_PUSH_PATH, c.SETTINGS_REPORT_PATH, c.KEY_SETTINGS_JSON,
            c.KEY_SETTINGS_SEQ, c.LIVE_OPEN_PATH, c.LIVE_CLOSE_PATH, c.LIVE_STATUS_PATH).forEach { v ->
            assertTrue("${f.name}: a const val = \"$v\"", Regex("const val \\w+\\s*=\\s*\"" + Regex.escape(v) + "\"").containsMatchIn(src))
        }
    }
}
