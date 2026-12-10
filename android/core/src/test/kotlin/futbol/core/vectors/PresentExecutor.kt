package futbol.core.vectors

import futbol.core.UnitSystem
import futbol.core.present.ActionBarModel
import futbol.core.present.BreakModel
import futbol.core.present.DataPageModel
import futbol.core.present.HealthNotes
import futbol.core.present.MenuModel
import futbol.core.present.PreMatchModel
import futbol.core.present.ShootoutModel
import futbol.core.present.SidelineModel
import futbol.core.present.SummaryModel
import futbol.core.record.MatchRecordBuilder
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import java.lang.reflect.Modifier
import kotlin.math.abs

/**
 * Executor for `present` vectors (task 4.13; shared/vectors/README.md "Table kinds"). Each case
 * reaches a controller state with [MatchExecutor.script] (store seed, then match steps), builds
 * the named presenter model and compares the `expect` fields with the model's properties, read
 * by reflection: only the given fields are compared, texts exactly, enums by name, Doubles with
 * [TableExecutors.DEFAULT_TOL]. A nested object compares only its given keys (`type` is the
 * variant's class name, for sealed Summary headers and pages); an array compares the whole list;
 * `{"size": n, "<index>": item}` compares a list's length and the given items; `{"isNull": true}`
 * at the top expects the builder to return null. A field the model does not have is a mismatch.
 */
object PresentExecutor {
    private val CASE = setOf("note", "store", "steps", "model", "args", "expect")
    private val ARGS = setOf("page", "menu", "distUnits", "speedUnits", "zones", "unsyncedCount")
    private val MODELS = setOf(
        "PreMatchModel", "DataPageModel", "SidelineModel", "BreakModel", "ShootoutModel",
        "SummaryModel", "MenuModel", "ActionBarModel", "HealthNotes",
    )
    private val MENUS = setOf(
        "matchMenu", "halfPrompt", "fullTimeDecision", "saveMenu", "settings",
        "halfLengthChoices", "etLengthChoices", "positionChoices",
    )

    private class Case(val script: MatchExecutor.Script, val build: (MatchExecutor.Rig) -> Any?, val expect: Node)

    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        val cases = v.top["cases"].arr(nonEmpty = true).map { parseCase(it) }
        return {
            val out = ArrayList<String>()
            cases.forEachIndexed { i, cs ->
                val where = "${v.id} case $i"
                val chk = TableExecutors.Check(where, out)
                chk.guard {
                    val rig = cs.script.run(where, out) ?: return@guard
                    val model = cs.build(rig)
                    val e = cs.expect.anyObj()
                    if (e.has("isNull")) { if (model != null) chk.eq("model", null, model::class.simpleName) }
                    else if (model == null) chk.eq("model", "a model", null)
                    else compareObj("", e, model, chk)
                }
            }
            out
        }
    }

    private fun parseCase(n: Node): Case {
        val o = n.obj(CASE, setOf("model", "expect"))
        val script = MatchExecutor.script(o.opt("store"), o.opt("steps"))
        val model = o["model"].enumName(MODELS)
        val a = o.opt("args")?.obj(ARGS)
        val page = a?.opt("page")?.int()
        val menu = a?.opt("menu")?.enumName(MENUS)
        fun units(k: String) = a?.opt(k)?.let { UnitSystem.valueOf(it.enumName(listOf("metric", "statute")).uppercase()) }
        val dist = units("distUnits") ?: UnitSystem.METRIC
        val speed = units("speedUnits") ?: dist
        val zones = a?.opt("zones")?.arr()?.map { it.int() }
        val unsynced = a?.opt("unsyncedCount")?.int() ?: 0
        val allowed: Set<String> = when (model) {
            "DataPageModel" -> setOf("page", "distUnits", "speedUnits", "zones")
            "SummaryModel" -> setOf("page", "distUnits", "speedUnits")
            "MenuModel" -> setOf("menu")
            "PreMatchModel" -> setOf("unsyncedCount")
            "BreakModel" -> setOf("distUnits")
            else -> emptySet()
        }
        a?.keys?.firstOrNull { it !in allowed }?.let { a[it].fail("arg \"$it\" is not used by $model") }
        if ((model == "DataPageModel" || model == "SummaryModel") && page == null) n.fail("$model needs args.page")
        if (model == "DataPageModel" && page !in 0..1) a!!["page"].fail("DataPageModel page is 0 or 1")
        if (model == "MenuModel" && menu == null) n.fail("MenuModel needs args.menu")
        val expect = o["expect"]
        val eo = expect.anyObj()
        if (eo.keys.isEmpty()) expect.fail("expect has no keys")
        if (eo.has("isNull") && (eo.keys.size != 1 || !eo["isNull"].bool())) expect.fail("isNull stands alone and is true")
        if (model == "HealthNotes") expect.obj(setOf("text"), setOf("text"))
        val build: (MatchExecutor.Rig) -> Any? = when (model) {
            "PreMatchModel" -> { r -> PreMatchModel.build(r.ctl, r.settings, unsynced) }
            "DataPageModel" -> { r ->
                val m = DataPageModel.build(r.ctl, r.settings, dist, speed, zones)
                if (page == 0) m.primary else m.secondary
            }
            "SidelineModel" -> { r -> SidelineModel.build(r.ctl, r.settings) }
            "BreakModel" -> { r -> BreakModel.build(r.ctl, dist) }
            "ShootoutModel" -> { r -> ShootoutModel.build(r.ctl) }
            "SummaryModel" -> { r ->
                val pages = SummaryModel.build(r.ctl, r.settings, dist, speed).pages
                pages.getOrNull(page!!) ?: error("Summary has ${pages.size} page(s), no page $page")
            }
            "ActionBarModel" -> { r -> ActionBarModel.build(r.ctl) }
            "HealthNotes" -> { r ->
                val input = MatchRecordBuilder.Input.from(r.ctl, "vector", "futbol", null)
                    ?: error("no Match_Record input (Summary not reached)")
                mapOf("text" to HealthNotes.format(MatchRecordBuilder.build(input, emptyList(), emptyList())))
            }
            else -> when (menu) {
                "matchMenu" -> { r -> MenuModel.matchMenu(r.ctl, r.settings) }
                "halfPrompt" -> { r -> MenuModel.halfPrompt(r.ctl) }
                "fullTimeDecision" -> { r -> MenuModel.fullTimeDecision(r.ctl) }
                "saveMenu" -> { r -> MenuModel.saveMenu(r.ctl) }
                "settings" -> { r -> MenuModel.settings(r.ctl, r.settings) }
                "halfLengthChoices" -> { r -> MenuModel.halfLengthChoices(r.settings) }
                "etLengthChoices" -> { r -> MenuModel.etLengthChoices(r.settings) }
                else -> { r -> MenuModel.positionChoices(r.settings) }
            }
        }
        return Case(script, build, expect)
    }

    /** The properties of [x] by name (Kotlin data class backing fields; a Map as is). */
    private fun fields(x: Any): Map<String, Any?> {
        if (x is Map<*, *>) return x.entries.associate { (k, v) -> k.toString() to v }
        val out = LinkedHashMap<String, Any?>()
        var cls: Class<*>? = x.javaClass
        while (cls != null && cls != Any::class.java) {
            for (f in cls.declaredFields) {
                if (Modifier.isStatic(f.modifiers) || f.isSynthetic) continue
                f.isAccessible = true
                out.putIfAbsent(f.name, f.get(x))
            }
            cls = cls.superclass
        }
        return out
    }

    private fun compareObj(path: String, want: Node.Obj, got: Any, c: TableExecutors.Check) {
        val fs = fields(got)
        for ((k, n) in want.entries()) {
            val p = if (path.isEmpty()) k else "$path.$k"
            when {
                k == "type" -> c.eq(p, n.str(), got.javaClass.simpleName)
                k !in fs -> c.eq(p, "a field of ${got.javaClass.simpleName}", "no such field (has ${fs.keys.joinToString()})")
                else -> compare(p, n, fs[k], c)
            }
        }
    }

    private fun compare(path: String, want: Node, got: Any?, c: TableExecutors.Check) {
        when {
            want.isNull -> c.eq(path, null, got?.let { show(it) })
            want.el is JsonArray -> {
                val items = want.arr()
                if (got !is List<*>) return c.eq(path, "a list", got?.let { show(it) })
                c.eq("$path.size", items.size.toLong(), got.size.toLong())
                if (got.size == items.size) items.forEachIndexed { i, n -> compare("$path[$i]", n, got[i], c) }
            }
            want.el is JsonObject -> {
                val o = want.anyObj()
                if (got is List<*>) {
                    for ((k, n) in o.entries()) {
                        if (k == "size") c.eq("$path.size", n.long(), got.size.toLong())
                        else {
                            val i = k.toIntOrNull() ?: n.fail("a list expectation has keys size and item indexes, got \"$k\"")
                            if (i !in got.indices) c.eq("$path[$i]", "an item", "list of ${got.size}")
                            else compare("$path[$i]", n, got[i], c)
                        }
                    }
                } else if (got == null) {
                    c.eq(path, "an object", null)
                } else {
                    compareObj(path, o, got, c)
                }
            }
            want.isString -> c.eq(path, want.str(), when (got) {
                is Enum<*> -> got.name
                is String -> got
                null -> null
                else -> show(got)
            })
            want.isBool -> c.eq(path, want.bool(), got)
            want.isNumber -> when (got) {
                is Double -> if (abs(want.double() - got) > TableExecutors.DEFAULT_TOL) c.eq(path, want.double(), got)
                is Float -> if (abs(want.double() - got) > TableExecutors.DEFAULT_TOL) c.eq(path, want.double(), got.toDouble())
                is Int, is Long -> c.eq(path, if (want.isInteger) want.long() else want.double(), (got as Number).toLong())
                else -> c.eq(path, want.double(), got?.let { show(it) })
            }
            else -> want.fail("unsupported expectation ${want.describe()}")
        }
    }

    private fun show(x: Any): String = when (x) {
        is Enum<*> -> x.name
        else -> x.toString()
    }
}
