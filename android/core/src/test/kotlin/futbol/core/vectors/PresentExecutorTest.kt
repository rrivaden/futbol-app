package futbol.core.vectors

import org.junit.jupiter.api.io.TempDir
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** The present executor's own rules: unknown fields and wrong values fail, strict args. */
class PresentExecutorTest {
    @TempDir
    lateinit var tmp: File

    private fun vector(case: String): VectorLoader.Loaded {
        val dir = File(tmp, "vectors").apply { mkdirs() }
        File(dir, "p.json").writeText("""{"id":"p-01","title":"t","targets":["android"],"kind":"present","cases":[$case]}""")
        return assertIs<VectorLoader.Loaded>(VectorLoader.load(tmp).single())
    }

    @Test
    fun matchingCasePasses() {
        val out = PresentExecutor.prepare(vector("""{"model":"ActionBarModel","expect":{"labelId":"ActStart","label":"Start"}}"""))()
        assertTrue(out.isEmpty(), out.joinToString("\n"))
    }

    @Test
    fun unknownFieldAndWrongTextFail() {
        val out = PresentExecutor.prepare(vector("""{"model":"ActionBarModel","expect":{"labl":"Start","label":"Go"}}"""))()
        assertEquals(2, out.size, out.joinToString("\n"))
        assertTrue(out[0].startsWith("p-01 case 0 labl: expected \"a field of ActionBarModel\""), out[0])
        assertTrue(out[1].startsWith("p-01 case 0 label: expected \"Go\" got \"Start\""), out[1])
    }

    @Test
    fun unusedArgIsMalformed() {
        val ex = runCatching { PresentExecutor.prepare(vector("""{"model":"ActionBarModel","args":{"page":0},"expect":{"label":"Start"}}""")) }.exceptionOrNull()
        assertIs<VectorFormatException>(ex)
        assertEquals("/cases/0/args/page", ex.pointer)
    }
}
