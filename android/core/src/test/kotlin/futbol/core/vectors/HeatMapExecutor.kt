package futbol.core.vectors

import futbol.core.heat.HeatMap
import futbol.core.heat.HeatMapModel
import futbol.core.record.MatchRecord
import futbol.core.record.MatchRecordCodec
import java.io.File

/**
 * Executor for `heatMap` table vectors (task 6.25; schema `case-heatMap`). Per case: the `record`
 * fixture under `shared/` must exist (else the vector is malformed) and decode with
 * [MatchRecordCodec]; [HeatMap.compute] with the `selection` must give exactly `noRoute`, or
 * `theta`, `frame`, `max` and `counts`.
 */
object HeatMapExecutor {
    private val CASE = setOf("note", "record", "selection", "expect")
    private val EXPECT = setOf("noRoute", "theta", "frame", "max", "counts")

    private class Want(
        val noRoute: Boolean,
        val theta: Pair<Long, Long>?,
        val frame: List<Long>?,
        val max: Int?,
        val counts: List<List<Int>>?,
    )

    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        val shared = VectorLoader.sharedDir()
        val runs = v.top["cases"].arr(nonEmpty = true).map { parseCase(it, shared) }
        return {
            val out = ArrayList<String>()
            runs.forEachIndexed { i, r -> val chk = TableExecutors.Check("${v.id} case $i", out); chk.guard { r(chk) } }
            out
        }
    }

    private fun parseCase(c: Node, shared: File): (TableExecutors.Check) -> Unit {
        val o = c.obj(CASE, CASE - "note")
        val path = o["record"].str()
        if (!Regex("^fixtures/(match-record|fit)/[A-Za-z0-9][A-Za-z0-9._-]*\\.json$").matches(path)) o["record"].fail("not a fixture path: $path")
        val file = File(shared, path)
        if (!file.isFile) o["record"].fail("record file not found under shared/: $path")
        val sel = o["selection"]
        val selection = if (sel.isString) {
            sel.enumName(listOf("whole"))
            HeatMap.Selection.Whole
        } else {
            val p = sel.int()
            if (p !in 1..4) sel.fail("selection is \"whole\" or a Period 1..4, got $p")
            HeatMap.Selection.Period(p)
        }
        val e = o["expect"].obj(EXPECT)
        val noRoute = e.opt("noRoute")?.let { if (!it.bool()) it.fail("noRoute is true when given"); true } ?: false
        if (noRoute && (e.has("max") || e.has("counts"))) e.node.fail("noRoute with max or counts")
        if (!noRoute && EXPECT.minus("noRoute").any { !e.has(it) }) e.node.fail("a grid needs theta, frame, max and counts")
        val want = Want(
            noRoute = noRoute,
            theta = e.opt("theta")?.obj(setOf("cos", "sin"), setOf("cos", "sin"))?.let { it["cos"].long() to it["sin"].long() },
            frame = e.opt("frame")?.obj(setOf("uMin", "vMin", "width", "height"), setOf("uMin", "vMin", "width", "height"))
                ?.let { f -> listOf("uMin", "vMin", "width", "height").map { f[it].long() } },
            max = e.opt("max")?.int(),
            counts = e.opt("counts")?.arr()?.also { if (it.size != HeatMap.ROWS) e["counts"].fail("counts has ${HeatMap.ROWS} rows") }
                ?.map { row -> row.arr().also { if (it.size != HeatMap.COLS) row.fail("a row has ${HeatMap.COLS} columns") }.map { it.int() } },
        )
        return { chk ->
            when (val d = MatchRecordCodec.decode(file.readBytes())) {
                is MatchRecordCodec.Decoded.Rejected -> chk.eq("record", "valid", "rejected (${d.rule})")
                is MatchRecordCodec.Decoded.Ok -> compare(chk, want, HeatMap.compute(d.record, selection))
            }
        }
    }

    private fun compare(chk: TableExecutors.Check, w: Want, got: HeatMapModel) {
        if (w.noRoute) return chk.eq("noRoute", true, got == HeatMapModel.NoRoute)
        if (got !is HeatMapModel.Grid) return chk.eq("grid", "a grid", "noRoute")
        chk.eq("theta", w.theta, got.cos to got.sin)
        chk.eq("frame", w.frame, listOf(got.uMin, got.vMin, got.width, got.height))
        chk.eq("max", w.max, got.max)
        val wc = w.counts!!
        for (r in 0 until HeatMap.ROWS) if (wc[r] != got.counts[r]) chk.eq("counts[$r]", wc[r], got.counts[r])
    }

    /** The case JSON for [record] at [path], as [HeatMapRecordingTest][futbol.core.heat.HeatMapRecordingTest] writes it. */
    fun caseOf(path: String, record: MatchRecord, selection: HeatMap.Selection): String {
        val sel = when (selection) {
            HeatMap.Selection.Whole -> "\"whole\""
            is HeatMap.Selection.Period -> selection.period.toString()
        }
        val expect = when (val g = HeatMap.compute(record, selection)) {
            HeatMapModel.NoRoute -> "{\"noRoute\": true}"
            is HeatMapModel.Grid ->
                "{\"theta\": {\"cos\": ${g.cos}, \"sin\": ${g.sin}}, " +
                    "\"frame\": {\"uMin\": ${g.uMin}, \"vMin\": ${g.vMin}, \"width\": ${g.width}, \"height\": ${g.height}}, " +
                    "\"max\": ${g.max}, \"counts\": [\n" +
                    g.counts.joinToString(",\n") { row -> "          [" + row.joinToString(", ") + "]" } + "\n        ]}"
        }
        return "      {\"record\": \"$path\", \"selection\": $sel,\n        \"expect\": $expect}"
    }
}
