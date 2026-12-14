package futbol.phone.e2e
import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.net.Uri
import android.util.Log
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.espresso.intent.Intents
import androidx.test.espresso.intent.Intents.intended
import androidx.test.espresso.intent.Intents.intending
import androidx.test.espresso.intent.matcher.IntentMatchers.hasAction
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import futbol.core.record.MatchRecordCodec
import futbol.phone.AndroidFixtures
import futbol.phone.MainActivity
import futbol.phone.PhoneApp
import java.io.File
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
/**
 * FIT_Import through the real "Import FIT file" button (task 6.34, Requirement 21.1): the system
 * picker (`ACTION_OPEN_DOCUMENT`) is stubbed with Espresso-Intents and returns a `file://` URI of
 * `shared/fixtures/fit/regulation-score.fit`, copied from the test APK assets into the app's cache.
 * The Match is in the app's store under the fixture's `fitActivityId`, decodes, and matches the
 * fixture's `.expected.json` on start, end and Period count. Phone only (no watch needed).
 */
@RunWith(AndroidJUnit4::class)
class FitImportE2ETest {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    @Before fun setUp() { Intents.init() }
    @After fun tearDown() { Intents.release() }
    @Test fun import_through_stubbed_picker() {
        val expected = JSONObject(String(AndroidFixtures.fit("$FIXTURE.expected.json"), Charsets.UTF_8))
        val fitId = expected.getJSONObject("import").getString("fitActivityId")
        val store = (context.applicationContext as PhoneApp).store
        // A previous run imported it already: start from no such Match, so the import is observed.
        store.findByFitActivityId(fitId)?.let { store.delete(it) }
        val file = File(context.cacheDir, "e2e/$FIXTURE.fit").apply {
            parentFile?.mkdirs()
            writeBytes(AndroidFixtures.fit("$FIXTURE.fit"))
        }
        intending(hasAction(Intent.ACTION_OPEN_DOCUMENT))
            .respondWith(Instrumentation.ActivityResult(Activity.RESULT_OK, Intent().setData(Uri.fromFile(file))))
        rule.onNodeWithTag("importFit").performClick()
        rule.waitUntil(30_000) { store.findByFitActivityId(fitId) != null }
        intended(hasAction(Intent.ACTION_OPEN_DOCUMENT))
        val id = store.findByFitActivityId(fitId)
        assertNotNull(id)
        val d = MatchRecordCodec.decode(store.getBytes(id!!)!!)
        assertTrue("imported record fails validation: $d", d is MatchRecordCodec.Decoded.Ok)
        val r = (d as MatchRecordCodec.Decoded.Ok).record
        assertEquals("garmin", r.app)
        assertEquals(expected.getLong("startEpochMs"), r.startEpochMs)
        assertEquals(expected.getLong("endEpochMs"), r.endEpochMs)
        assertEquals(expected.getJSONArray("periods").length(), r.periods.size)
        Log.i("FutbolE2e", "E2E RESULT d3c.fit_import=$id periods=${r.periods.size}")
        file.delete()
    }
    private companion object { const val FIXTURE = "regulation-score" }
}
