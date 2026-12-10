package futbol.core.vectors

import futbol.core.GpsQuality
import org.junit.jupiter.api.io.TempDir
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** The match executor's own rules: strict steps and expect keys, monotonic t, mismatches stop the run. */
class MatchExecutorTest {
    @TempDir
    lateinit var tmp: File

    private fun vector(steps: String, final: String = ""): VectorLoader.Loaded {
        val dir = File(tmp, "vectors").apply { mkdirs() }
        File(dir, "m.json").writeText(
            """{"id":"m-01","title":"t","targets":["android"],"kind":"match","store":{"halfLen":1,"scoreOn":null},"steps":[$steps]$final}""",
        )
        return assertIs<VectorLoader.Loaded>(VectorLoader.load(tmp).single())
    }

    private fun malformedAt(v: VectorLoader.Loaded): String {
        val ex = runCatching { MatchExecutor.prepare(v) }.exceptionOrNull()
        assertIs<VectorFormatException>(ex)
        return ex.pointer
    }

    private val kickoff = """{"t":0,"metrics":{"gpsQuality":4,"hr":100},"do":"button","expect":{"state":"PLAYING","gps":"on","recorder":["create","start"],"facts":{"halfLen":1,"home":0,"etLen":null}}}"""

    @Test
    fun matchingVectorPasses() {
        val v = vector("$kickoff,{\"t\":61000,\"do\":\"tick\",\"expect\":{\"endHalfDue\":true,\"alerts\":{\"endOfHalf\":1}}}", ""","final":{"period":1}""")
        val out = MatchExecutor.prepare(v)()
        assertTrue(out.isEmpty(), out.joinToString("\n"))
    }

    @Test
    fun mismatchStopsAtTheFailingStep() {
        val v = vector("""$kickoff,{"t":1000,"expect":{"state":"PAUSED","period":2}},{"t":2000,"expect":{"state":"HALFTIME"}}""", ""","final":{"period":3}""")
        val out = MatchExecutor.prepare(v)()
        assertEquals(2, out.size, out.joinToString("\n"))
        assertTrue(out[0].startsWith("m-01 step 1 state: expected PAUSED got PLAYING"), out[0])
        assertTrue(out[1].startsWith("m-01 step 1 period: expected 2 got 1"), out[1])
    }

    @Test
    fun unknownExpectKeyIsMalformed() {
        assertEquals("/steps/0/expect/stat", malformedAt(vector("""{"t":0,"do":"button","expect":{"stat":"PLAYING"}}""")))
    }

    @Test
    fun timeGoingBackwardsIsMalformed() {
        assertEquals("/steps/1/t", malformedAt(vector("""{"t":5,"do":"button"},{"t":4,"do":"tick"}""")))
    }

    @Test
    fun returnsOnACallWithoutResultIsMalformed() {
        assertEquals("/steps/0/expect/returns", malformedAt(vector("""{"t":0,"do":"button","expect":{"returns":true}}""")))
    }

    @Test
    fun argumentWithoutItsDoIsMalformed() {
        assertEquals("/steps/0/home", malformedAt(vector("""{"t":0,"do":"button","home":true}""")))
    }

    @Test
    fun gpsQualityFollowsPreMatchViewRule() {
        assertEquals(listOf(GpsQuality.NONE, GpsQuality.NONE, GpsQuality.NONE, GpsQuality.WEAK, GpsQuality.OK, GpsQuality.OK),
            listOf(null, 0, 1, 2, 3, 4).map { MatchExecutor.gpsQuality(it) })
    }
}
