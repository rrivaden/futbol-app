package futbol.wear.sync
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
/**
 * Task 6.29: pins the settings and live contract the phone relies on. The phone's
 * `SyncContractTest.matchesWearWatchContract` reads `WatchContract.kt` as text, so each value must
 * also stay a `const val NAME = "value"` line there.
 */
class WatchContractTest {
    private val expected = linkedMapOf(
        "SETTINGS_PREFIX" to "/futbol/settings/",
        "SETTINGS_PUSH_PATH" to "/futbol/settings/push",
        "SETTINGS_REPORT_PATH" to "/futbol/settings/report",
        "KEY_JSON" to "json",
        "KEY_SEQ" to "seq",
        "LIVE_PREFIX" to "/futbol/live/",
        "LIVE_OPEN" to "/futbol/live/open",
        "LIVE_CLOSE" to "/futbol/live/close",
        "LIVE_STATUS" to "/futbol/live/status",
        "CAPABILITY_WATCH" to "futbol_watch",
    )
    @Test fun constantsArePinned() {
        val c = WatchContract
        assertEquals(
            expected.values.toList(),
            listOf(c.SETTINGS_PREFIX, c.SETTINGS_PUSH_PATH, c.SETTINGS_REPORT_PATH, c.KEY_JSON, c.KEY_SEQ,
                c.LIVE_PREFIX, c.LIVE_OPEN, c.LIVE_CLOSE, c.LIVE_STATUS, c.CAPABILITY_WATCH),
        )
        assertTrue(c.SETTINGS_PUSH_PATH.startsWith(c.SETTINGS_PREFIX) && c.SETTINGS_REPORT_PATH.startsWith(c.SETTINGS_PREFIX))
        listOf(c.LIVE_OPEN, c.LIVE_CLOSE, c.LIVE_STATUS).forEach { assertTrue(it.startsWith(c.LIVE_PREFIX)) }
    }
    /** The source keeps the `const val NAME = "value"` form the phone's D3 test matches. */
    @Test fun sourceHasEveryConstAsTheTextThePhoneReads() {
        val src = File("src/main/kotlin/futbol/wear/sync/WatchContract.kt").readText()
        expected.forEach { (n, v) -> assertTrue("$n", src.contains("const val $n = \"$v\"")) }
    }
    /** wear.xml declares the watch capability; the manifest routes the push path to OutboxListenerService. */
    @Test fun capabilityAndManifestFilter() {
        assertTrue(File("src/main/res/values/wear.xml").readText().contains("<item>${WatchContract.CAPABILITY_WATCH}</item>"))
        val manifest = File("src/main/AndroidManifest.xml").readText()
        assertTrue(manifest.contains("com.google.android.gms.wearable.DATA_CHANGED"))
        assertTrue(manifest.contains("android:pathPrefix=\"${WatchContract.SETTINGS_PUSH_PATH}\""))
        assertTrue(!manifest.contains("pathPrefix=\"/futbol/live"))
    }
}
