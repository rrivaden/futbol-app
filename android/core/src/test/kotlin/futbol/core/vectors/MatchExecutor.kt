package futbol.core.vectors

import futbol.core.GpsQuality
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.testfakes.FakeAlerts
import futbol.core.testfakes.FakeGps
import futbol.core.testfakes.FakeJournal
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeMetrics
import futbol.core.testfakes.FakeRecorder
import futbol.core.testfakes.FakeStore
import futbol.core.testfakes.FakeTime

private typealias Action = (MatchExecutor.Rig) -> Any?
private typealias CheckFn = (MatchExecutor.Rig, Any?, TableExecutors.Check) -> Unit

/**
 * Executor for `match` vectors. Mirrors `tools/vectorgen/gen.mjs` `emitMatch` / `emitStep` /
 * `emitExpect`: FakeTime(0), fakes, `store` seeded (null = absent), settings loaded, then per
 * step: set t, apply metrics, run `do`, check `expect`; then `final`. Garmin's generated test
 * stops at the first step whose checks fail; this executor does the same (later steps depend on
 * the state) and reports every mismatch of that step.
 *
 * Kotlin mapping of Garmin reads (phase-4-4 conventions): `rec.<fact>` → `rec.facts?.<fact>`
 * (Garmin's setSessionFields / setKnockoutFields values; null until first written), `life(rec)`
 * → `rec.calls` (Kotlin logs lifecycle calls only), `gpsQuality` (Position.QUALITY_*) →
 * [GpsQuality] by the `PreMatchView.gpsStatus` rule (null or < 2 NONE, 2 WEAK, else OK).
 */
object MatchExecutor {
    private val TOP = setOf("id", "kind", "title", "targets", "store", "steps", "final")
    private val STEP = setOf("t", "note", "metrics", "do", "home", "scored", "on", "key", "value", "expect")
    private val METRICS = setOf("nullInfo", "distanceM", "hr", "avgHr", "maxHr", "speedMps", "maxSpeedMps", "calories", "gpsQuality", "hrSensorOk")
    private val EXPECT = setOf(
        "state", "period", "endReason", "clockMs", "stoppageMs", "periodPlayingMs", "totalPlayingMs",
        "periodSidelineMs", "totalSidelineMs", "halftimeMs", "summaryElapsedMs", "alertCount", "decidedCount",
        "home", "away", "pens", "locked", "endHalfDue", "isLastPeriod", "offersExtraTime", "breakKind",
        "returns", "gps", "alerts", "recorder", "facts", "periodStats",
    )
    private val ALERTS = setOf("endOfHalf", "goalTick", "shootoutDecided", "sidelineOn", "sidelineOff")
    private val FACTS = setOf("halfLen", "numPeriods", "position", "home", "away", "etLen", "penHome", "penAway")
    private val PS_INT = setOf("period", "durationMs", "stoppageMs", "playingMs", "sidelineMs", "avgHr", "maxHr")
    private val PS_FLOAT = setOf("distanceM", "maxSpeedMps")
    private val RECORDER_CALLS = setOf("create", "start", "stop", "addLap", "save", "discard")
    private val SETTING_KEYS = setOf("halfLen", "etLen", "knockout", "numPeriods", "position", "scoreOn", "clockDown")
    private val BOOL_SETTINGS = setOf("knockout", "scoreOn", "clockDown")
    /** do names Garmin runs; true marks the calls that return a Boolean (gen.mjs DO_CALLS). */
    private val DO = mapOf(
        "button" to false, "resumeTap" to false, "stopTap" to false, "endHalfConfirmed" to false,
        "endMatchConfirmed" to false, "fullTimeEndMatch" to false, "extraTime" to false, "penalties" to false,
        "kick" to false, "undoKick" to true, "endShootoutConfirmed" to false, "summaryDone" to false,
        "save" to true, "discardConfirmed" to true, "resume" to false, "goal" to false, "undoGoal" to true,
        "lock" to false, "setting" to true, "tick" to false, "appExit" to false,
        // New Cores only (task 4.7).
        "recorderLost" to false, "recorderFails" to false,
    )
    private val NEW_CORE_TOP = setOf("restore", "journal", "endRecovered")

    /** The rig of one run. */
    class Rig(storeSeed: Map<String, Stored>) {
        val time = FakeTime(0)
        val rec = FakeRecorder(time)
        val met = FakeMetrics(rec)
        val gps = FakeGps()
        val alr = FakeAlerts()
        val store = FakeStore().also { it.data.putAll(storeSeed) }
        val settings = SettingsModel(store).also { it.load() }
        val journal = FakeJournal()
        val logger = FakeLogger()
        val ctl = MatchController(rec, met, gps, alr, time, settings, journal, logger)
    }


    private fun act(f: Action): Action = f
    private fun chk(f: CheckFn): CheckFn = f

    private class Step(val index: Int, val t: Long, val metrics: List<(FakeMetrics) -> Unit>, val action: Action?, val checks: List<CheckFn>?)

    /** Gpsquality number (Position.QUALITY_*) to the Core value, as `PreMatchView.gpsStatus`. */
    fun gpsQuality(q: Int?): GpsQuality = when {
        q == null || q < 2 -> GpsQuality.NONE
        q == 2 -> GpsQuality.WEAK
        else -> GpsQuality.OK
    }

    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        for (k in NEW_CORE_TOP) if (v.top.has(k)) v.top[k].fail("not yet (task 4.9): $k")
        v.top.node.obj(TOP, setOf("id", "kind", "steps"))
        val seed = LinkedHashMap<String, Stored>()
        v.top.opt("store")?.let { s ->
            for ((k, n) in s.anyObj().entries()) n.stored()?.let { seed[k] = it }
        }
        var lastT = -1L
        val steps = v.top["steps"].arr(nonEmpty = true).mapIndexed { i, n ->
            val st = parseStep(i, n)
            if (st.t < lastT) n.obj(STEP)["t"].fail("t goes backwards (${st.t} after $lastT)")
            lastT = maxOf(lastT, st.t)
            st
        }
        val final = v.top.opt("final")?.let { parseExpect(it, null) }
        return {
            val out = ArrayList<String>()
            val rig = Rig(seed)
            run loop@{
                for (s in steps) {
                    val chk = TableExecutors.Check("${v.id} step ${s.index}", out)
                    val before = out.size
                    var r: Any? = null
                    try {
                        rig.time.now = s.t
                        s.metrics.forEach { it(rig.met) }
                        if (s.action != null) r = s.action.invoke(rig)
                        s.checks?.forEach { it(rig, r, chk) }
                    } catch (e: Exception) {
                        out += "${v.id} step ${s.index} threw ${e::class.simpleName}: ${e.message}"
                    }
                    if (out.size > before) return@loop
                }
                if (final != null) {
                    val chk = TableExecutors.Check("${v.id} final", out)
                    try {
                        final.forEach { it(rig, null, chk) }
                    } catch (e: Exception) {
                        out += "${v.id} final threw ${e::class.simpleName}: ${e.message}"
                    }
                }
            }
            out
        }
    }

    private fun parseStep(i: Int, n: Node): Step {
        val o = n.obj(STEP, setOf("t"))
        val t = o["t"].long()
        if (t < 0) o["t"].fail("t must be >= 0")
        val metrics = o.opt("metrics")?.let { parseMetrics(it) } ?: emptyList()
        val doName = o.opt("do")?.let { d ->
            val name = d.str()
            if (name !in DO) d.fail("unknown do \"$name\"")
            name
        }
        // Arguments are required by, and only allowed with, their do.
        fun arg(key: String, needed: Boolean) {
            if (needed && !o.has(key)) n.fail("do \"$doName\" needs \"$key\"")
            if (!needed && o.has(key)) o[key].fail("\"$key\" is not allowed with do ${doName?.let { "\"$it\"" } ?: "(none)"}")
        }
        arg("home", doName == "goal" || doName == "kick")
        arg("scored", doName == "kick")
        arg("on", doName == "lock")
        arg("key", doName == "setting")
        arg("value", doName == "setting")
        val action: Action? = when (doName) {
            null -> null
            "button" -> act { r -> r.ctl.onButton() }
            "resumeTap" -> act { r -> r.ctl.onResumeTapped() }
            "stopTap" -> act { r -> r.ctl.onStopTapped() }
            "endHalfConfirmed" -> act { r -> r.ctl.onEndHalfConfirmed() }
            "endMatchConfirmed" -> act { r -> r.ctl.onEndMatchConfirmed() }
            "fullTimeEndMatch" -> act { r -> r.ctl.onFullTimeEndMatch() }
            "extraTime" -> act { r -> r.ctl.onExtraTimeChosen() }
            "penalties" -> act { r -> r.ctl.onPenaltiesChosen() }
            "kick" -> { val h = o["home"].bool(); val s = o["scored"].bool(); act { r -> r.ctl.onKick(h, s) } }
            "undoKick" -> act { r -> r.ctl.onUndoKick() }
            "endShootoutConfirmed" -> act { r -> r.ctl.onEndShootoutConfirmed() }
            "summaryDone" -> act { r -> r.ctl.onSummaryDone() }
            "save" -> act { r -> r.ctl.onSaveChosen() }
            "discardConfirmed" -> act { r -> r.ctl.onDiscardConfirmed() }
            "resume" -> act { r -> r.ctl.onResumeChosen() }
            "goal" -> { val h = o["home"].bool(); act { r -> r.ctl.onGoal(h) } }
            "undoGoal" -> act { r -> r.ctl.onUndoGoal() }
            "lock" -> { val on = o["on"].bool(); act { r -> r.ctl.setLocked(on) } }
            "tick" -> act { r -> r.ctl.tick() }
            "appExit" -> act { r -> r.ctl.onAppExit() }
            "recorderLost" -> act { r -> r.ctl.onRecorderLost() }
            "recorderFails" -> act { r -> r.rec.failNext = true }
            "setting" -> settingAction(o["key"].enumName(SETTING_KEYS), o["value"])
            else -> n.fail("unknown do \"$doName\"")
        }
        val checks = o.opt("expect")?.let { parseExpect(it, doName) }
        if (o.keys.none { it == "metrics" || it == "do" || it == "expect" }) n.fail("a step needs metrics, do or expect")
        return Step(i, t, metrics, action, checks)
    }

    private fun settingAction(key: String, value: Node): Action {
        if (key in BOOL_SETTINGS && !value.isBool) value.fail("the $key setting takes a Boolean on Garmin, got ${value.describe()}")
        val arg = value.settingArg()
        return when (key) {
            "halfLen" -> act { r -> r.ctl.applyHalfLength(arg) }
            "etLen" -> act { r -> r.ctl.applyEtLength(arg) }
            "numPeriods" -> act { r -> r.ctl.applyNumPeriods(arg) }
            "position" -> act { r -> r.ctl.applyPosition(arg) }
            "knockout" -> act { r -> r.ctl.applyKnockout(arg) }
            "scoreOn" -> act { r -> r.ctl.applyScoreEnabled(arg) }
            "clockDown" -> act { r -> r.ctl.applyClockDown(arg) }
            else -> value.fail("unknown setting $key")
        }
    }

    private fun parseMetrics(n: Node): List<(FakeMetrics) -> Unit> {
        val o = n.obj(METRICS)
        if (o.keys.isEmpty()) n.fail("metrics has no keys")
        return o.entries().map { (k, v) ->
            when (k) {
                "nullInfo" -> { val b = v.bool(); { m: FakeMetrics -> m.nullInfo = b } }
                "distanceM" -> { val d = v.doubleOrNull(); { m: FakeMetrics -> m.distanceM = d } }
                "speedMps" -> { val d = v.doubleOrNull(); { m: FakeMetrics -> m.speedMps = d } }
                "maxSpeedMps" -> { val d = v.doubleOrNull(); { m: FakeMetrics -> m.maxSpeedMps = d } }
                "hr" -> { val x = v.intOrNull(); { m: FakeMetrics -> m.hr = x } }
                "avgHr" -> { val x = v.intOrNull(); { m: FakeMetrics -> m.avgHr = x } }
                "maxHr" -> { val x = v.intOrNull(); { m: FakeMetrics -> m.maxHr = x } }
                "calories" -> { val x = v.intOrNull(); { m: FakeMetrics -> m.calories = x } }
                "gpsQuality" -> {
                    val q = v.intOrNull()
                    if (q != null && (q < 0 || q > 4)) v.fail("gpsQuality is 0..4 (Position.QUALITY_*), got $q")
                    val g = gpsQuality(q);
                    { m: FakeMetrics -> m.gps = g }
                }
                "hrSensorOk" -> { val b = if (v.isNull) null else v.bool(); { m: FakeMetrics -> m.hrSensorOk = b } }
                else -> v.fail("unknown metrics key $k")
            }
        }
    }

    private fun num(x: Any?): Any? = when (x) {
        is Int -> x.toLong()
        is Short -> x.toLong()
        is Byte -> x.toLong()
        else -> x
    }

    private fun eqN(what: String, want: Long?, get: (Rig) -> Number?): CheckFn = { r, _, c -> c.eq(what, want, num(get(r))) }

    private fun parseExpect(n: Node, doName: String?): List<CheckFn> {
        val o = n.obj(EXPECT)
        if (o.keys.isEmpty()) n.fail("expect has no keys")
        val out = ArrayList<CheckFn>()
        for ((k, v) in o.entries()) {
            out += when (k) {
                "state" -> { val w = MatchState.Id.valueOf(v.enumName(MatchState.Id.entries.map { it.name })); chk { r, _, c -> c.eq("state", w, r.ctl.getState()) } }
                "endReason" -> {
                    val w = if (v.isNull) null else {
                        MatchState.EndReason.valueOf(v.enumName(MatchState.EndReason.entries.map { it.name }))
                    }
                    ;chk { r, _, c -> c.eq("endReason", w, r.ctl.endReason()) }
                }
                "breakKind" -> { val w = Periods.BreakKind.valueOf(v.enumName(Periods.BreakKind.entries.map { it.name })); chk { r, _, c -> c.eq("breakKind", w, r.ctl.breakKind()) } }
                "period" -> eqN(k, v.long()) { it.ctl.getPeriod() }
                "clockMs" -> eqN(k, v.long()) { it.ctl.clockMs() }
                "stoppageMs" -> eqN(k, v.long()) { it.ctl.stoppageMs() }
                "periodPlayingMs" -> eqN(k, v.long()) { it.ctl.periodPlayingMs() }
                "totalPlayingMs" -> eqN(k, v.longOrNull()) { it.ctl.totalPlayingMs() }
                "periodSidelineMs" -> eqN(k, v.long()) { it.ctl.periodSidelineMs() }
                "totalSidelineMs" -> eqN(k, v.longOrNull()) { it.ctl.totalSidelineMs() }
                "halftimeMs" -> eqN(k, v.long()) { it.ctl.halftimeMs() }
                "summaryElapsedMs" -> eqN(k, v.longOrNull()) { it.ctl.summaryElapsedMs() }
                "alertCount" -> eqN(k, v.long()) { it.ctl.alertCount() }
                "decidedCount" -> eqN(k, v.long()) { it.ctl.decidedCount() }
                "home" -> eqN(k, v.longOrNull()) { it.ctl.homeScore() }
                "away" -> eqN(k, v.longOrNull()) { it.ctl.awayScore() }
                "locked" -> { val w = v.bool(); chk { r, _, c -> c.eq(k, w, r.ctl.isLocked()) } }
                "endHalfDue" -> { val w = v.bool(); chk { r, _, c -> c.eq(k, w, r.ctl.endHalfDue()) } }
                "isLastPeriod" -> { val w = v.bool(); chk { r, _, c -> c.eq(k, w, r.ctl.isLastPeriod()) } }
                "offersExtraTime" -> { val w = v.bool(); chk { r, _, c -> c.eq(k, w, r.ctl.offersExtraTime()) } }
                "gps" -> { val w = v.enumName(listOf("on", "off")) == "on"; chk { r, _, c -> c.eq("gps", w, r.gps.enabled) } }
                "returns" -> {
                    if (doName == null) v.fail("returns needs a do")
                    if (DO[doName] != true) v.fail("do \"$doName\" returns nothing on Garmin")
                    val w = v.bool()
                    ;chk { _, ret, c -> c.eq("returns", w, ret) }
                }
                "alerts" -> {
                    val a = v.obj(ALERTS)
                    if (a.keys.isEmpty()) v.fail("alerts has no keys")
                    val list = a.entries().map { (an, cn) ->
                        val w = cn.long()
                        val get: (FakeAlerts) -> Int = when (an) {
                            "endOfHalf" -> { x -> x.endOfHalfCount }
                            "goalTick" -> { x -> x.goalTickCount }
                            "shootoutDecided" -> { x -> x.shootoutDecidedCount }
                            "sidelineOn" -> { x -> x.sidelineOnCount }
                            else -> { x -> x.sidelineOffCount }
                        }
                        an to (w to get)
                    }
                    ;chk { r, _, c -> for ((an, p) in list) c.eq("alerts.$an", p.first, p.second(r.alr).toLong()) }
                }
                "recorder" -> {
                    val w = v.arr().map { it.enumName(RECORDER_CALLS) }.joinToString(",")
                    ;chk { r, _, c -> c.eq("recorder", w, r.rec.calls.filter { it in RECORDER_CALLS }.joinToString(",")) }
                }
                "facts" -> {
                    val f = v.obj(FACTS)
                    if (f.keys.isEmpty()) v.fail("facts has no keys")
                    val list = f.entries().map { (fn, x) -> fn to x.longOrNull() }
                    ;chk { r, _, c ->
                        val facts = r.rec.facts
                        for ((fn, w) in list) {
                            val got: Int? = when (fn) {
                                "halfLen" -> facts?.halfLen
                                "numPeriods" -> facts?.numPeriods
                                "position" -> facts?.position
                                "home" -> facts?.home
                                "away" -> facts?.away
                                "etLen" -> facts?.etLen
                                "penHome" -> facts?.penHome
                                else -> facts?.penAway
                            }
                            c.eq("facts.$fn", w, got?.toLong())
                        }
                    }
                }
                "pens" -> {
                    if (v.isNull) { chk { r, _, c -> c.eq("pens", null, r.ctl.shootout()?.let { "a Shootout" }) } }
                    else {
                        val p = v.obj(setOf("home", "away", "homeKicks", "awayKicks"), setOf("home", "away"))
                        val h = p["home"].long(); val a = p["away"].long()
                        val hk = p.opt("homeKicks")?.long(); val ak = p.opt("awayKicks")?.long()
                        ;chk { r, _, c ->
                            val sh = r.ctl.shootout()
                            if (sh == null) c.eq("pens", "a Shootout", null)
                            else {
                                c.eq("pens.home", h, sh.score(true).toLong())
                                c.eq("pens.away", a, sh.score(false).toLong())
                                if (hk != null) c.eq("pens.homeKicks", hk, sh.kicks(true).toLong())
                                if (ak != null) c.eq("pens.awayKicks", ak, sh.kicks(false).toLong())
                            }
                        }
                    }
                }
                "periodStats" -> parsePeriodStats(v)
                else -> v.fail("unknown expect key $k")
            }
        }
        return out
    }

    private fun parsePeriodStats(v: Node): CheckFn {
        val items = v.arr().map { it.obj(PS_INT + PS_FLOAT, setOf("period")) }
        val parsed = items.map { o -> o.entries().map { (f, x) -> f to (if (f in PS_FLOAT) x.doubleOrNull() else x.longOrNull()) } }
        return { r, _, c ->
            val ps = r.ctl.periodStats()
            c.eq("periodStats.size", parsed.size.toLong(), ps.size.toLong())
            if (ps.size == parsed.size) {
                parsed.forEachIndexed { i, fields ->
                    val s = ps[i]
                    for ((f, w) in fields) {
                        val what = "periodStats[$i].$f"
                        when (f) {
                            "distanceM" -> c.near(what, w as Double?, s.distanceM, TableExecutors.DEFAULT_TOL)
                            "maxSpeedMps" -> c.near(what, w as Double?, s.maxSpeedMps, TableExecutors.DEFAULT_TOL)
                            "period" -> c.eq(what, w, s.period.toLong())
                            "durationMs" -> c.eq(what, w, s.durationMs)
                            "stoppageMs" -> c.eq(what, w, s.stoppageMs)
                            "playingMs" -> c.eq(what, w, s.playingMs)
                            "sidelineMs" -> c.eq(what, w, s.sidelineMs)
                            "avgHr" -> c.eq(what, w, s.avgHr?.toLong())
                            "maxHr" -> c.eq(what, w, s.maxHr?.toLong())
                        }
                    }
                }
            }
        }
    }

    /** A stored value (`{ "float": x }` is a Float; null is absent), as TableExecutors. */
    private fun Node.stored(): Stored? = when {
        isNull -> null
        isBool -> Stored.Bool(bool())
        isString -> Stored.Text(str())
        isInteger -> long().let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) Stored.Int(it.toInt()) else Stored.Long(it) }
        el is kotlinx.serialization.json.JsonObject -> Stored.Double(obj(setOf("float"), setOf("float"))["float"].double())
        isNumber -> Stored.Double(double())
        else -> fail("a stored value is a number, boolean, string, { \"float\": x } or null; got ${describe()}")
    }

    /** A setter argument as Garmin's `mcStored`: Int (Long beyond 32 bits), Float, Boolean, String. */
    private fun Node.settingArg(): Any? = when (val s = stored()) {
        null -> null
        is Stored.Int -> s.value
        is Stored.Long -> s.value
        is Stored.Bool -> s.value
        is Stored.Text -> s.value
        is Stored.Double -> s.value.toFloat()
    }
}
