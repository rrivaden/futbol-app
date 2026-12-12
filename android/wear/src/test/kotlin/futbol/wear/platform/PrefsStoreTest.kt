package futbol.wear.platform

import android.content.Context
import android.content.SharedPreferences
import org.robolectric.RuntimeEnvironment
import futbol.core.Logger
import futbol.core.Stored
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.lang.reflect.Proxy

/** Requirement 6.2 (phase 5 plan §6 "5.2"): every `Stored` variant, unsupported type, throwing and failing store. */
@RunWith(RobolectricTestRunner::class)
class PrefsStoreTest {
    private val lines = mutableListOf<String>()
    private val log = object : Logger {
        override fun e(tag: String, msg: String) { lines += "E $msg" }
        override fun w(tag: String, msg: String) { lines += "W $msg" }
        override fun i(tag: String, msg: String) { lines += "I $msg" }
        override fun d(tag: String, msg: String) { lines += "D $msg" }
    }
    private val context: Context = RuntimeEnvironment.getApplication()
    private val store = PrefsStore.of(context, log)

    @Test
    fun everyVariantRoundTrips() {
        val values = listOf(
            "i" to Stored.Int(45), "l" to Stored.Long(1L shl 40), "b" to Stored.Bool(true),
            "d" to Stored.Double(0.5), "t" to Stored.Text("hello"),
        )
        values.forEach { (k, v) -> assertTrue(store.set(k, v)) }
        values.forEach { (k, v) -> assertEquals(v, store.get(k)) }
        // A second instance reads the same file.
        assertEquals(Stored.Int(45), PrefsStore.of(context, log).get("i"))
        assertNull(store.get("absent"))
    }

    @Test
    fun overwriteWithAnotherTypeReturnsTheNewTypeForTheCoreToJudge() {
        store.set("halfLength", Stored.Int(45))
        store.set("halfLength", Stored.Text("45"))
        assertEquals(Stored.Text("45"), store.get("halfLength"))
    }

    @Test
    fun unsupportedStoredTypeReadsAsAbsent() {
        context.getSharedPreferences(PrefsStore.NAME, Context.MODE_PRIVATE).edit().putStringSet("s", setOf("a")).commit()
        assertNull(store.get("s"))
    }

    @Test
    fun throwingStoreReadsAbsentAndWritesFalse() {
        val throwing = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, _, _ ->
            throw IllegalStateException("disk")
        } as SharedPreferences
        val s = PrefsStore(throwing, log)
        assertNull(s.get("halfLength"))
        assertFalse(s.set("halfLength", Stored.Int(45)))
        assertEquals(2, lines.count { it.startsWith("W ") })
    }

    @Test
    fun commitFalseIsAFailedWrite() {
        lateinit var editor: SharedPreferences.Editor
        editor = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { _, m, _ ->
            if (m.name == "commit") false else editor
        } as SharedPreferences.Editor
        val prefs = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, m, _ ->
            if (m.name == "edit") editor else throw UnsupportedOperationException(m.name)
        } as SharedPreferences
        assertFalse(PrefsStore(prefs, log).set("halfLength", Stored.Int(45)))
    }
}
