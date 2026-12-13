package futbol.phone
import java.io.File
/**
 * Shared fixtures for the phone JVM tests (plan 6.1). Created in task 6.1 and edited by nobody
 * after: a later task that needs another helper writes its own file.
 *
 * The repository root is found by walking up from `user.dir` (Gradle runs the tests in
 * `android/phone`) to the first directory that has `shared/fixtures`.
 */
object Fixtures {
    val repoRoot: File by lazy {
        var d: File? = File(System.getProperty("user.dir")).absoluteFile
        while (d != null && !File(d, "shared/fixtures").isDirectory) d = d.parentFile
        d ?: error("no shared/fixtures above ${System.getProperty("user.dir")}")
    }
    val shared: File get() = File(repoRoot, "shared")
    val matchRecordDir: File get() = File(shared, "fixtures/match-record")
    val fitDir: File get() = File(shared, "fixtures/fit")
    /** `shared/fixtures/match-record/<name>` (name with or without `.json`). */
    fun matchRecord(name: String): ByteArray =
        File(matchRecordDir, if (name.endsWith(".json")) name else "$name.json").readBytes()
    /** Top-level `*.json` fixtures of `shared/fixtures/match-record`, sorted; [prefix] filters names. */
    fun matchRecordFiles(prefix: String = ""): List<File> =
        matchRecordDir.listFiles { f -> f.isFile && f.name.endsWith(".json") && f.name.startsWith(prefix) }
            .orEmpty().sortedBy { it.name }
    /** `shared/fixtures/fit/<name>`. */
    fun fit(name: String): ByteArray = File(fitDir, name).readBytes()
    /** Every file in `shared/fixtures/fit` with [suffix], sorted. */
    fun fitFiles(suffix: String = ".fit"): List<File> =
        fitDir.listFiles { f -> f.isFile && f.name.endsWith(suffix) }.orEmpty().sortedBy { it.name }
    /** A file of the phone module (relative to `android/phone`). */
    fun moduleFile(path: String): File = File(repoRoot, "android/phone/$path")
    /** A file of the Wear module (relative to `android/wear`). */
    fun wearFile(path: String): File = File(repoRoot, "android/wear/$path")
}
