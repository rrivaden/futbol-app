package futbol.core.record

// Task 7.7, reverse direction (Requirement 9.6): the records the Apple_Core test suite encodes
// into shared/fixtures/match-record/generated/apple-*.json (git-ignored, written by
// MatchRecordPropertyTests) decode in the Android_Core: each one passes the validator, decodes,
// and survives decode(encode(decoded)). With no apple-*.json file the test fails with
// "run scripts/apple.sh core-test-docker first", so a missing input never passes silently.
// Not part of :core:test (Apple writes after Android in CI); run by :core:crossCoreTest
// (scripts/android.sh cross-core-test).
import java.io.File
import kotlin.test.Test
import kotlin.test.fail

class CrossCoreRecordTest {
    @Test
    fun appleRecordsDecode() {
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        val dir = File(shared, "fixtures/match-record/generated")
        val files = (dir.listFiles { f -> f.isFile && f.name.startsWith("apple-") && f.name.endsWith(".json") } ?: emptyArray())
            .sortedBy { it.name }
        if (files.isEmpty()) {
            println("cross-core: no Apple record in ${dir.path}")
            fail("run scripts/apple.sh core-test-docker first")
        }
        val failures = files.mapNotNull { f ->
            when (val d = MatchRecordCodec.decode(f.readBytes())) {
                is MatchRecordCodec.Decoded.Rejected -> "${f.name}: ${d.rule}"
                is MatchRecordCodec.Decoded.Ok ->
                    if (MatchRecordCodec.decode(MatchRecordCodec.encode(d.record)) != d) "${f.name}: re-encode round trip" else null
            }
        }
        println("cross-core: checked ${files.size} Apple records")
        if (failures.isNotEmpty()) fail("Apple records rejected: ${failures.joinToString("; ")}")
    }
}
