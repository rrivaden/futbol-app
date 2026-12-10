package futbol.core.vectors

import org.junit.jupiter.api.io.TempDir
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** The runner's own rules: strict keys with file and pointer, unique ids, mismatches reported per case. */
class VectorLoaderTest {
    @TempDir
    lateinit var tmp: File

    private fun load(vararg files: Pair<String, String>): List<VectorLoader.Entry> {
        val dir = File(tmp, "vectors").apply { mkdirs() }
        for ((name, text) in files) File(dir, name).writeText(text)
        return VectorLoader.load(tmp)
    }

    private val back = """{"id":"b-01","title":"t","targets":["android"],"kind":"back","cases":[
        {"locked":false,"state":"PLAYING","expect":true},
        {"locked":false,"state":"PRE_MATCH","expect":true},
        {"locked":true,"state":"SUMMARY","expect":false}]}"""

    @Test
    fun unknownTopLevelKeyIsMalformedWithPointer() {
        val e = load("a.json" to """[{"id":"a-01","title":"t","targets":["android"],"kind":"back","cases":[],"extra":1}]""")
        val m = assertIs<VectorLoader.Malformed>(e.single())
        assertEquals("a.json", m.file)
        assertEquals("/0/extra", m.error.pointer)
    }

    @Test
    fun unknownCaseKeyIsMalformedAtPrepare() {
        val e = load("a.json" to """{"id":"a-01","title":"t","targets":["android"],"kind":"back","cases":[{"locked":false,"state":"PLAYING","expct":true}]}""")
        val v = assertIs<VectorLoader.Loaded>(e.single())
        val ex = runCatching { TableExecutors.prepare(v) }.exceptionOrNull()
        assertIs<VectorFormatException>(ex)
        assertEquals("/cases/0/expct", ex.pointer)
    }

    @Test
    fun duplicateIdAcrossFilesIsMalformed() {
        val e = load("a.json" to back, "b.json" to back)
        assertIs<VectorLoader.Loaded>(e[0])
        val m = assertIs<VectorLoader.Malformed>(e[1])
        assertEquals("/id", m.error.pointer)
    }

    @Test
    fun everyCaseMismatchIsReported() {
        val v = assertIs<VectorLoader.Loaded>(load("a.json" to back).single())
        val out = TableExecutors.prepare(v)()
        assertEquals(2, out.size, out.joinToString("\n"))
        assertTrue(out[0].startsWith("b-01 case 1 onBack: expected true got false"), out[0])
        assertTrue(out[1].startsWith("b-01 case 2 onBack: expected false got true"), out[1])
    }
}
