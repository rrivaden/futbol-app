package futbol.phone
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
// Task 6.1, plan D8 and D12: the source manifest of :phone and the futbol_phone capability.
// `scripts/android.sh lint` checks the merged manifests for INTERNET (Requirement 15.1).
class ManifestTest {
    private val ns = "http://schemas.android.com/apk/res/android"
    private fun parse(path: String) = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        .newDocumentBuilder().parse(Fixtures.moduleFile(path)).documentElement
    private val manifest = parse("src/main/AndroidManifest.xml")
    private fun elements(parent: Element, tag: String): List<Element> {
        val n = parent.getElementsByTagName(tag)
        return (0 until n.length).map { n.item(it) as Element }
    }
    private fun Element.a(name: String) = getAttributeNS(ns, name)
    private fun actions(e: Element) = elements(e, "action").map { it.a("name") }
    @Test
    fun onlyTheSixHealthConnectWritePermissions() {
        val perms = elements(manifest, "uses-permission").map { it.a("name") }.toSet()
        val want = listOf("EXERCISE", "EXERCISE_ROUTE", "HEART_RATE", "SPEED", "DISTANCE", "TOTAL_CALORIES_BURNED")
            .map { "android.permission.health.WRITE_$it" }.toSet()
        assertEquals(want, perms)
        val text = Fixtures.moduleFile("src/main/AndroidManifest.xml").readText()
        assertTrue("no INTERNET", !Regex("android:name=\"android.permission.INTERNET\"").containsMatchIn(text))
        assertTrue("no storage permission", !Regex("android:name=\"android.permission.[A-Z_]*(STORAGE|MEDIA)[A-Z_]*\"").containsMatchIn(text))
    }
    @Test
    fun healthConnectQueryRationaleActivityAndAlias() {
        assertEquals(listOf("com.google.android.apps.healthdata"),
            elements(elements(manifest, "queries").single(), "package").map { it.a("name") })
        val app = elements(manifest, "application").single()
        assertEquals(".PhoneApp", app.a("name"))
        assertEquals("false", app.a("allowBackup"))
        val rationale = elements(app, "activity").single { it.a("name") == ".PermissionsRationaleActivity" }
        assertEquals("true", rationale.a("exported"))
        assertEquals(listOf("androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"), actions(rationale))
        val alias = elements(app, "activity-alias").single()
        assertEquals("ViewPermissionUsageActivity", alias.a("name"))
        assertEquals(".PermissionsRationaleActivity", alias.a("targetActivity"))
        assertEquals("android.permission.START_VIEW_PERMISSION_USAGE", alias.a("permission"))
        assertEquals(listOf("android.intent.action.VIEW_PERMISSION_USAGE"), actions(alias))
        assertEquals(listOf("android.intent.category.HEALTH_PERMISSIONS"), elements(alias, "category").map { it.a("name") })
        val main = elements(app, "activity").single { it.a("name") == ".MainActivity" }
        assertEquals(listOf("android.intent.action.MAIN"), actions(main))
    }
    @Test
    fun listenerServiceFiltersMatchAndSettingsReportOnly() {
        val app = elements(manifest, "application").single()
        val svc = elements(app, "service").single()
        assertEquals(".sync.PhoneListenerService", svc.a("name"))
        assertEquals("true", svc.a("exported"))
        val filters = elements(svc, "intent-filter")
        assertTrue(filters.all { actions(it) == listOf("com.google.android.gms.wearable.DATA_CHANGED") })
        val data = filters.flatMap { elements(it, "data") }
        assertTrue(data.all { it.a("scheme") == "wear" && it.a("host") == "*" })
        assertEquals(listOf("/futbol/match", "/futbol/settings/report"), data.map { it.a("pathPrefix") })
        assertTrue(PhoneSyncContract.MATCH_PREFIX.startsWith(data[0].a("pathPrefix")))
        assertEquals(PhoneSyncContract.SETTINGS_REPORT_PATH, data[1].a("pathPrefix"))
    }
    @Test
    fun declaresTheFutbolPhoneCapability() {
        val res = parse("src/main/res/values/wear.xml")
        val arr = elements(res, "string-array").single { it.getAttribute("name") == "android_wear_capabilities" }
        assertEquals(listOf(PhoneSyncContract.CAPABILITY_PHONE), elements(arr, "item").map { it.textContent.trim() })
    }
}
