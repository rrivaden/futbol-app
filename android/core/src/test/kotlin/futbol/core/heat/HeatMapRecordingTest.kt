package futbol.core.heat

import futbol.core.record.MatchRecordCodec
import futbol.core.vectors.HeatMapExecutor
import futbol.core.vectors.VectorLoader
import java.io.File
import kotlin.test.Test
import kotlin.test.assertTrue

/**
 * Records the fixture-sized Heat_Map cases (task 6.25, plan D2 step 1): for every
 * `shared/fixtures/match-record/valid-*.json` with route items, the whole Match and each Period,
 * computed by [HeatMap.compute], written to `android/core/build/heat-map/recorded.json`. It
 * never writes under `shared/`. The cases were copied once into `shared/vectors/heat-map.json`
 * and reviewed; that vector, not this file, is the reference from then on (README: do not
 * record again).
 */
class HeatMapRecordingTest {
    @Test
    fun record() {
        val shared = VectorLoader.sharedDir()
        val dir = File(shared, "fixtures/match-record")
        val cases = ArrayList<String>()
        val files = dir.listFiles { f -> f.isFile && f.name.startsWith("valid-") && f.name.endsWith(".json") }!!.sortedBy { it.name }
        for (f in files) {
            val r = (MatchRecordCodec.decode(f.readBytes()) as MatchRecordCodec.Decoded.Ok).record
            if (r.route.isEmpty()) continue
            val path = "fixtures/match-record/${f.name}"
            cases += HeatMapExecutor.caseOf(path, r, HeatMap.Selection.Whole)
            for (p in r.periods) cases += HeatMapExecutor.caseOf(path, r, HeatMap.Selection.Period(p.period))
        }
        val out = File("build/heat-map/recorded.json")
        out.parentFile.mkdirs()
        out.writeText("[\n" + cases.joinToString(",\n") + "\n]\n")
        assertTrue(cases.isNotEmpty())
    }
}
