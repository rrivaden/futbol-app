package futbol.core.vectors

import futbol.core.Format
import futbol.core.HrZones
import futbol.core.InputPolicy
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.SettingsModel
import futbol.core.Shootout
import futbol.core.Stored
import futbol.core.UnitSystem
import futbol.core.Units
import futbol.core.testfakes.FakeStore
import kotlin.math.abs

/** One prepared case: runs it and records mismatches. */
private typealias CaseRun = (TableExecutors.Check) -> Unit

/**
 * Executors for the table kinds. Each one parses every case strictly first ([prepare] throws a
 * [VectorFormatException] for a malformed case, so the vector is reported as malformed), then
 * runs all cases and returns every mismatch as `<id> case <n> <what>: expected X got Y`, the
 * same lines `capture.sh` prints on Garmin. Argument interpretation follows
 * `tools/vectorgen/gen.mjs` `emitCase`.
 */
object TableExecutors {
    /** Default absolute tolerance for floating-point expectations (shared/vectors/README.md). */
    const val DEFAULT_TOL = 0.001

    val KINDS = setOf(
        "tap", "swipe", "back", "consumesUnmapped", "periods", "format", "scoreLine", "units",
        "hrZones", "settingsLoad", "settingsSet", "shootout",
    )

    private val STATES = MatchState.Id.entries.map { it.name }
    private val ACTIONS = InputPolicy.Action.entries.map { it.name }
    private val SWIPE = mapOf(
        "up" to InputPolicy.SWIPE_UP, "right" to InputPolicy.SWIPE_RIGHT,
        "down" to InputPolicy.SWIPE_DOWN, "left" to InputPolicy.SWIPE_LEFT,
    )

    /** Collects mismatches of one case. */
    class Check(private val where: String, private val out: MutableList<String>) {
        fun eq(what: String, want: Any?, got: Any?) {
            if (want != got) out += "$where $what: expected ${show(want)} got ${show(got)}"
        }

        fun near(what: String, want: Double?, got: Double?, tol: Double) {
            if (want == null || got == null) return eq(what, want, got)
            if (abs(want - got) > tol) out += "$where $what: expected $want got $got (tolerance $tol)"
        }

        /** Runs [block]; an exception from the Core is a mismatch, not a crash of the whole vector. */
        fun guard(block: () -> Unit) {
            try {
                block()
            } catch (e: Exception) {
                out += "$where threw ${e::class.simpleName}: ${e.message}"
            }
        }

        private fun show(v: Any?): String = when (v) {
            null -> "null"
            is String -> "\"$v\""
            else -> v.toString()
        }
    }

    /** Parses every case of [v]; the returned function runs them and returns the mismatches. */
    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        val cases = v.top["cases"].arr(nonEmpty = true)
        val runs: List<CaseRun> = cases.map { c ->
            when (v.kind) {
                "tap" -> tap(c)
                "swipe" -> swipe(c)
                "back" -> back(c)
                "consumesUnmapped" -> consumesUnmapped(c)
                "periods" -> periods(c)
                "format" -> format(c)
                "scoreLine" -> scoreLine(c)
                "units" -> units(c)
                "hrZones" -> hrZones(c)
                "settingsLoad" -> settings(c, set = false)
                "settingsSet" -> settings(c, set = true)
                "shootout" -> shootout(c)
                else -> error("not a table kind: ${v.kind}")
            }
        }
        return {
            val out = ArrayList<String>()
            runs.forEachIndexed { i, r -> val chk = Check("${v.id} case $i", out); chk.guard { r(chk) } }
            out
        }
    }

    private fun case(f: CaseRun): CaseRun = f

    private fun Node.state(): MatchState.Id = MatchState.Id.valueOf(enumName(STATES))

    private fun tap(c: Node): CaseRun {
        val o = c.obj(setOf("note", "state", "locked", "page", "x", "y", "w", "h", "scoreOn", "expect"),
            setOf("state", "locked", "page", "x", "y", "w", "h", "scoreOn", "expect"))
        val st = o["state"].state(); val locked = o["locked"].bool(); val page = o["page"].int()
        val x = o["x"].int(); val y = o["y"].int(); val w = o["w"].int(); val h = o["h"].int()
        val scoreOn = o["scoreOn"].bool()
        val want = InputPolicy.Action.valueOf(o["expect"].enumName(ACTIONS))
        return { it.eq("onTap", want, InputPolicy.onTap(st, locked, page, x, y, w, h, scoreOn)) }
    }

    private fun swipe(c: Node): CaseRun {
        val o = c.obj(setOf("note", "locked", "dir", "page", "pageCount", "expect"), setOf("locked", "dir", "page", "pageCount", "expect"))
        val locked = o["locked"].bool(); val dir = SWIPE.getValue(o["dir"].enumName(SWIPE.keys))
        val page = o["page"].int(); val count = o["pageCount"].int(); val want = o["expect"].int()
        return { it.eq("onSwipe", want, InputPolicy.onSwipe(locked, dir, page, count)) }
    }

    private fun back(c: Node): CaseRun {
        val o = c.obj(setOf("note", "locked", "state", "expect"), setOf("locked", "state", "expect"))
        val locked = o["locked"].bool(); val st = o["state"].state(); val want = o["expect"].bool()
        return { it.eq("onBack", want, InputPolicy.onBack(locked, st)) }
    }

    private fun consumesUnmapped(c: Node): CaseRun {
        val o = c.obj(setOf("note", "state", "expect"), setOf("state", "expect"))
        val st = o["state"].state(); val want = o["expect"].bool()
        return { it.eq("consumesUnmapped", want, InputPolicy.consumesUnmapped(st)) }
    }

    private fun periods(c: Node): CaseRun {
        val o = c.obj(setOf("note", "p", "n", "halfMin", "etMin", "expect"), setOf("p", "n", "expect"))
        val p = o["p"].int(); val n = o["n"].int()
        val e = o["expect"].obj(setOf("kind", "label", "isEt", "isLastRegulation", "isLastEt", "lengthMin", "breakKind", "endKind"))
        if (e.keys.isEmpty()) e.node.fail("expect has no keys")
        val checks = ArrayList<CaseRun>()
        for ((k, node) in e.entries()) {
            val run: CaseRun = when (k) {
                "kind" -> { val w = Periods.Kind.valueOf(node.enumName(Periods.Kind.entries.map { it.name })); case { it.eq(k, w, Periods.kind(p, n)) } }
                "label" -> { val w = node.str(); case { it.eq(k, w, Periods.label(p, n)) } }
                "isEt" -> { val w = node.bool(); case { it.eq(k, w, Periods.isEt(p, n)) } }
                "isLastRegulation" -> { val w = node.bool(); case { it.eq(k, w, Periods.isLastRegulation(p, n)) } }
                "isLastEt" -> { val w = node.bool(); case { it.eq(k, w, Periods.isLastEt(p, n)) } }
                "lengthMin" -> {
                    val w = node.int(); val half = o["halfMin"].int(); val et = o["etMin"].int()
                    case { it.eq(k, w, Periods.lengthMin(p, n, half, et)) }
                }
                "breakKind" -> { val w = Periods.BreakKind.valueOf(node.enumName(Periods.BreakKind.entries.map { it.name })); case { it.eq(k, w, Periods.breakKind(p, n)) } }
                "endKind" -> { val w = Periods.EndKind.valueOf(node.enumName(Periods.EndKind.entries.map { it.name })); case { it.eq(k, w, Periods.endKind(p, n)) } }
                else -> node.fail("unreadable key $k")
            }
            checks.add(run)
        }
        return { chk -> checks.forEach { it(chk) } }
    }

    /** `format.args` typing: integers beyond Int range -> Long, other integers -> Int, decimals -> Float. */
    private fun Node.metricArg(): Number? = when {
        isNull -> null
        isInteger -> long().let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) it.toInt() else it }
        else -> double().toFloat()
    }

    private fun format(c: Node): CaseRun {
        val o = c.obj(setOf("note", "fn", "args", "expect"), setOf("fn", "args", "expect"))
        val fn = o["fn"].enumName(listOf("mmss", "displayClockMs", "isCountingDown", "plusMmss", "metric"))
        val a = o["args"].arr()
        fun arity(n: Int) { if (a.size != n) o["args"].fail("$fn takes $n arguments, got ${a.size}") }
        val ex = o["expect"]
        return when (fn) {
            "mmss" -> { arity(1); val ms = a[0].longOrNull(); val w = ex.str(); case { it.eq(fn, w, Format.mmss(ms)) } }
            "plusMmss" -> { arity(1); val ms = a[0].long(); val w = ex.str(); case { it.eq(fn, w, Format.plusMmss(ms)) } }
            "displayClockMs" -> {
                arity(3); val cl = a[0].long(); val hm = a[1].long(); val cd = a[2].bool(); val w = ex.long()
                case { it.eq(fn, w, Format.displayClockMs(cl, hm, cd)) }
            }
            "isCountingDown" -> {
                arity(3); val cl = a[0].long(); val hm = a[1].long(); val cd = a[2].bool(); val w = ex.bool()
                case { it.eq(fn, w, Format.isCountingDown(cl, hm, cd)) }
            }
            else -> { arity(2); val v = a[0].metricArg(); val d = a[1].int(); val w = ex.str(); case { it.eq(fn, w, Format.metric(v, d)) } }
        }
    }

    private fun scoreLine(c: Node): CaseRun {
        val o = c.obj(setOf("note", "home", "away", "penHome", "penAway", "expect"), setOf("home", "away", "penHome", "penAway", "expect"))
        val h = o["home"].intOrNull(); val a = o["away"].intOrNull()
        val ph = o["penHome"].intOrNull(); val pa = o["penAway"].intOrNull(); val w = o["expect"].strOrNull()
        return { it.eq("scoreLine", w, Format.scoreLine(h, a, ph, pa)) }
    }

    private fun units(c: Node): CaseRun {
        val o = c.obj(setOf("note", "fn", "value", "units", "tol", "expect"), setOf("fn", "value", "units", "expect"))
        val fn = o["fn"].enumName(listOf("distance", "speed"))
        val value = o["value"].doubleOrNull()
        val u = if (o["units"].enumName(listOf("metric", "statute")) == "metric") UnitSystem.METRIC else UnitSystem.STATUTE
        val tol = o.opt("tol")?.double() ?: DEFAULT_TOL
        val w = o["expect"].doubleOrNull()
        return { it.near(fn, w, if (fn == "distance") Units.distance(value, u) else Units.speed(value, u), tol) }
    }

    private fun hrZones(c: Node): CaseRun {
        val o = c.obj(setOf("note", "zones", "maxHr", "hr", "expect"), setOf("expect"))
        if (o.has("zones") == o.has("maxHr")) c.fail("exactly one of zones and maxHr")
        val e = o["expect"].obj(setOf("zone", "zones"))
        if (e.keys.isEmpty()) e.node.fail("expect has no keys")
        val maxHr = o.opt("maxHr")?.int()
        val zones: List<Int>? = o.opt("zones")?.let { z -> if (z.isNull) null else z.arr().map { it.int() } }
        val wantZones = e.opt("zones")?.let { z -> if (z.isNull) null else z.arr().map { it.int() } }
        if (e.has("zones") && maxHr == null) e["zones"].fail("expect.zones needs maxHr")
        val hasZone = e.has("zone")
        val wantZone = e.opt("zone")?.intOrNull()
        if (hasZone != o.has("hr")) c.fail(if (hasZone) "expect.zone needs hr" else "hr given without expect.zone")
        val hr = o.opt("hr")?.intOrNull()
        return { chk ->
            val bounds = if (maxHr != null) HrZones.fromMaxHr(maxHr) else zones
            if (e.has("zones")) chk.eq("fromMaxHr", wantZones, bounds)
            if (hasZone) chk.eq("zoneFor", wantZone, HrZones.zoneFor(hr, bounds))
        }
    }

    // ---- settings ----

    private val SETTING_KEYS = setOf("halfLen", "numPeriods", "position", "scoreOn", "clockDown", "etLen", "knockout", "maxHr", "remindOff")

    /** A stored value (`{ "float": x }` is a Float; null is absent), mapped as `storedOf` does. */
    internal fun Node.stored(): Stored? = when {
        isNull -> null
        isBool -> Stored.Bool(bool())
        isString -> Stored.Text(str())
        isInteger -> long().let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) Stored.Int(it.toInt()) else Stored.Long(it) }
        el is kotlinx.serialization.json.JsonObject -> Stored.Double(obj(setOf("float"), setOf("float"))["float"].double())
        else -> fail("a stored value is an integer, boolean, string, { \"float\": x } or null; got ${describe()}")
    }

    /** A setter argument: the Kotlin value the UI would pass (Float for `{ "float": x }`). */
    private fun Node.settingArg(): Any? = when (val s = stored()) {
        null -> null
        is Stored.Int -> s.value
        is Stored.Long -> s.value
        is Stored.Bool -> s.value
        is Stored.Text -> s.value
        is Stored.Double -> s.value.toFloat()
    }

    internal fun Node.newCoreKey(): String {
        val k = enumName(SETTING_KEYS)
        if (k == "remindOff") fail("remindOff is Garmin only (the new Cores have no recording reminder)")
        return k
    }

    internal fun read(s: SettingsModel, k: String): Any? = when (k) {
        "halfLen" -> s.halfLength()
        "numPeriods" -> s.numPeriods()
        "position" -> s.position()
        "scoreOn" -> s.scoreEnabled()
        "clockDown" -> s.clockDown()
        "etLen" -> s.etLength()
        "knockout" -> s.knockout()
        "maxHr" -> s.maxHr()
        else -> error("unreadable setting $k")
    }

    internal fun Node.values(): List<Pair<String, Any?>> =
        anyObj().entries().map { (k, n) ->
            val key = Node(n.file, n.pointer, kotlinx.serialization.json.JsonPrimitive(k)).newCoreKey()
            key to when {
                n.isNull -> null
                key in setOf("scoreOn", "clockDown", "knockout") -> n.bool()
                else -> n.int()
            }
        }

    /** Expected store writes: key -> the Stored value written. */
    internal fun Node.writes(): Map<String, Stored?> =
        anyObj().entries().associate { (k, n) ->
            Node(n.file, n.pointer, kotlinx.serialization.json.JsonPrimitive(k)).newCoreKey()
            k to n.stored()
        }

    private fun settings(c: Node, set: Boolean): CaseRun {
        val o = if (set) c.obj(setOf("note", "store", "key", "value", "minAllowed", "expect"), setOf("key", "value", "expect"))
        else c.obj(setOf("note", "store", "expect", "writes"), setOf("store", "expect"))
        val seed: List<Pair<String, Stored?>> = o.opt("store")?.anyObj()?.entries()?.map { (k, n) ->
            Node(n.file, n.pointer, kotlinx.serialization.json.JsonPrimitive(k)).newCoreKey()
            k to n.stored()
        } ?: emptyList()
        val values: List<Pair<String, Any?>>
        val writes: Map<String, Stored?>?
        var setter: ((SettingsModel) -> Boolean)? = null
        var wantReturns = false
        if (set) {
            val key = o["key"].newCoreKey()
            if (key == "remindOff") o["key"].fail("no setter for remindOff")
            val arg = o["value"].settingArg()
            if ((key == "numPeriods") != o.has("minAllowed")) c.fail("minAllowed is given only and always for numPeriods")
            val min = o.opt("minAllowed")?.int() ?: 0
            setter = when (key) {
                "halfLen" -> { s -> s.setHalfLength(arg) }
                "numPeriods" -> { s -> s.setNumPeriods(arg, min) }
                "position" -> { s -> s.setPosition(arg) }
                "scoreOn" -> { s -> s.setScoreEnabled(arg) }
                "clockDown" -> { s -> s.setClockDown(arg) }
                "etLen" -> { s -> s.setEtLength(arg) }
                "knockout" -> { s -> s.setKnockout(arg) }
                else -> { s -> s.setMaxHr(arg) }
            }
            val e = o["expect"].obj(setOf("returns", "values", "writes"), setOf("returns"))
            wantReturns = e["returns"].bool()
            values = e.opt("values")?.values() ?: emptyList()
            writes = e.opt("writes")?.writes()
        } else {
            values = o["expect"].values()
            writes = o.opt("writes")?.writes()
        }
        val call = setter
        return { chk ->
            val store = FakeStore()
            for ((k, v) in seed) if (v != null) store.data[k] = v
            var before = store.data.toMap()
            var count0 = 0
            val s = SettingsModel(store)
            s.load()
            if (call != null) {
                count0 = store.writeCount
                before = store.data.toMap()
                chk.eq("returns", wantReturns, call(s))
            }
            for ((k, w) in values) chk.eq(k, w, read(s, k))
            if (writes != null) checkWrites(chk, writes, before, store, count0)
        }
    }

    /** The exact set of store writes since [count0]: count, and every key against [before] or [writes]. */
    internal fun checkWrites(chk: Check, writes: Map<String, Stored?>, before: Map<String, Stored>, store: FakeStore, count0: Int) {
        chk.eq("writes", writes.size, store.writeCount - count0)
        for (k in (store.data.keys + writes.keys).toSortedSet()) {
            val want = if (k in writes) writes[k] else before[k]
            if (k in writes && k !in store.data) chk.eq("store $k", "a write", "none")
            else chk.eq("store $k", want, store.data[k])
        }
    }

    // ---- shootout ----

    private fun shootout(c: Node): CaseRun {
        val o = c.obj(setOf("note", "ops", "expect"), setOf("ops", "expect"))
        val ops: List<Pair<(Shootout) -> Boolean, Boolean?>> = o["ops"].arr().map { n ->
            val op = n.anyObj()["op"].enumName(listOf("add", "undo"))
            val x = if (op == "add") n.obj(setOf("op", "home", "scored", "returns"), setOf("op", "home", "scored"))
            else n.obj(setOf("op", "returns"), setOf("op"))
            val ret = x.opt("returns")?.bool()
            if (op == "add") {
                val h = x["home"].bool(); val sc = x["scored"].bool()
                Pair({ s: Shootout -> s.add(h, sc) }, ret)
            } else Pair({ s: Shootout -> s.undo() }, ret)
        }
        val e = o["expect"].obj(setOf("home", "away", "homeKicks", "awayKicks", "size", "decided", "winner"))
        if (e.keys.isEmpty()) e.node.fail("expect has no keys")
        val reads: List<Pair<String, Pair<Any, (Shootout) -> Any>>> = e.entries().map { (k, n) ->
            k to when (k) {
                "home" -> n.int() to { s: Shootout -> s.score(true) }
                "away" -> n.int() to { s: Shootout -> s.score(false) }
                "homeKicks" -> n.int() to { s: Shootout -> s.kicks(true) }
                "awayKicks" -> n.int() to { s: Shootout -> s.kicks(false) }
                "size" -> n.int() to { s: Shootout -> s.size() }
                "decided" -> n.bool() to { s: Shootout -> s.isDecided() }
                else -> Shootout.Winner.valueOf(n.enumName(Shootout.Winner.entries.map { it.name })) to { s: Shootout -> s.winner() }
            }
        }
        return { chk ->
            val s = Shootout()
            ops.forEachIndexed { i, (call, ret) ->
                val r = call(s)
                if (ret != null) chk.eq("ops[$i] returns", ret, r)
            }
            for ((k, p) in reads) chk.eq(k, p.first, p.second(s))
        }
    }
}
