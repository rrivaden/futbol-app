// Feature: multi-platform-watch-apps, Property 1: Vectors pass (this runner is the property test)
package futbol.core.vectors

import org.junit.jupiter.api.DynamicNode
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.util.stream.Stream
import kotlin.test.fail

/**
 * Vector_Runner (task 4.5, Requirements 2.4, 11.4, 11.6; design Property 1): one dynamic test per
 * Behaviour_Vector in `shared/vectors` that targets `android`, named `<file> / <id>`. A malformed
 * vector fails as its own test `<file>#<index> malformed`. A table vector runs every case and
 * reports all mismatches; a match vector stops at the first step with a mismatch, as on Garmin; a vector of a kind without an executor fails, it is never skipped.
 */
class VectorRunnerTest {
    /** Kinds whose executor arrives in a later task. */
    private val pending = mapOf(
        "heatMap" to "6.21-6.27",
    )

    @TestFactory
    fun vectors(): Stream<DynamicNode> {
        val entries = VectorLoader.load(VectorLoader.sharedDir())
        val tests = ArrayList<DynamicNode>()
        val skipped = ArrayList<String>()
        var ran = 0
        for (e in entries) {
            when (e) {
                is VectorLoader.Malformed -> tests += DynamicTest.dynamicTest("${e.file}#${e.index} malformed") { throw AssertionError(e.error.message, e.error) }
                is VectorLoader.Loaded -> {
                    if (VectorLoader.TARGET !in e.targets) {
                        skipped += e.id
                        continue
                    }
                    ran++
                    tests += vectorTest(e)
                }
            }
        }
        println("Vector_Runner: ran $ran, skipped ${skipped.size} (no android target): ${skipped.joinToString()}")
        tests += DynamicTest.dynamicTest("at least one android vector") {
            if (ran < 1) fail("no vector targets android under ${VectorLoader.sharedDir()}/vectors")
        }
        return tests.stream()
    }

    private fun vectorTest(v: VectorLoader.Loaded): DynamicNode {
        val name = "${v.file} / ${v.id}"
        pending[v.kind]?.let { task ->
            return DynamicTest.dynamicTest(name) { fail("${v.id}: unsupported kind ${v.kind} (task $task)") }
        }
        // Parse strictly before running, so a malformed table is reported as malformed.
        val run = try {
            when (v.kind) {
                "match" -> MatchExecutor.prepare(v)
                "present" -> PresentExecutor.prepare(v)
                "settingsPush" -> SettingsPushExecutor.prepare(v)
                "liveStatus" -> LiveStatusExecutor.prepare(v)
                else -> TableExecutors.prepare(v)
            }
        } catch (e: VectorFormatException) {
            return DynamicTest.dynamicTest("${v.file}#${v.index} malformed") { throw AssertionError(e.message, e) }
        }
        return DynamicTest.dynamicTest(name) {
            val mismatches = run()
            if (mismatches.isNotEmpty()) fail("${mismatches.size} mismatch(es):\n" + mismatches.joinToString("\n"))
        }
    }
}
