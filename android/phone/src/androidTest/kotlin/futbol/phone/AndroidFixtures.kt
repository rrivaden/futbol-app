package futbol.phone
import androidx.test.platform.app.InstrumentationRegistry
/**
 * Shared fixtures in instrumented tests (6.6, 6.34). `android/phone/build.gradle.kts` adds
 * `shared/fixtures` as an androidTest assets directory, so the test APK has
 * the `.json` files of `assets/match-record` and the `.fit` files of `assets/fit`. Created in task 6.1.
 */
object AndroidFixtures {
    private val assets get() = InstrumentationRegistry.getInstrumentation().context.assets
    fun matchRecord(name: String): ByteArray =
        assets.open("match-record/" + if (name.endsWith(".json")) name else "$name.json").use { it.readBytes() }
    fun fit(name: String): ByteArray = assets.open("fit/$name").use { it.readBytes() }
    fun list(dir: String): List<String> = assets.list(dir).orEmpty().sorted()
}
