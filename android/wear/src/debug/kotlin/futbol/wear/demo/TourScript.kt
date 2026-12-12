package futbol.wear.demo
import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Stored
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
/**
 * The `tour` vector (`shared/vectors/tour.json`) as a demo script. Small debug-only parser: the
 * Core's vector executor lives in `:core` test sources, so it is not on the app classpath. The
 * `do` vocabulary is the vector runner's (`MatchExecutor.parseStep`); `metrics` entries are not
 * applied (the demo metrics come from the HR and route fixtures). Expectations are checked so
 * a mismatch shows in logcat and fails the debug tour test; `periodStats` is left to the Core
 * vector runner.
 */
class TourScript(val store: Map<String, Stored>, val steps: List<Step>, val final: JsonObject?) {
    class Step(val index: Int, val t: Long, val doName: String?, val o: JsonObject) {
        val note: String? get() = (o["note"] as? JsonPrimitive)?.content
        val expect: JsonObject? get() = o["expect"] as? JsonObject
    }
    companion object {
        private val DO = setOf(
            "button", "resumeTap", "stopTap", "endHalfConfirmed", "endMatchConfirmed", "fullTimeEndMatch",
            "extraTime", "penalties", "kick", "undoKick", "endShootoutConfirmed", "summaryDone", "save",
            "discardConfirmed", "resume", "goal", "undoGoal", "lock", "setting", "tick",
        )
        fun parse(json: String): TourScript {
            val root = Json.parseToJsonElement(json)
            val v = (if (root is JsonArray) root.first() else root).jsonObject
            val store = LinkedHashMap<String, Stored>()
            (v["store"] as? JsonObject)?.forEach { (k, n) -> stored(n)?.let { store[k] = it } }
            var last = -1L
            val steps = v.getValue("steps").jsonArray.mapIndexed { i, n ->
                val o = n.jsonObject
                val t = o.getValue("t").jsonPrimitive.longOrNull ?: error("step $i: t")
                require(t >= last) { "step $i: t goes backwards" }
                last = t
                val d = (o["do"] as? JsonPrimitive)?.content
                require(d == null || d in DO) { "step $i: do \"$d\" is not in the demo vocabulary" }
                Step(i, t, d, o)
            }
            return TourScript(store, steps, v["final"] as? JsonObject)
        }
        private fun stored(n: JsonElement): Stored? {
            val p = n as? JsonPrimitive ?: return null
            if (p is JsonNull) return null
            p.booleanOrNull?.let { if (!p.isString) return Stored.Bool(it) }
            p.intOrNull?.let { return Stored.Int(it) }
            return if (p.isString) Stored.Text(p.content) else null
        }
        internal fun arg(p: JsonElement?): Any? {
            val x = p as? JsonPrimitive ?: return null
            if (x is JsonNull) return null
            if (!x.isString) x.booleanOrNull?.let { return it }
            return x.intOrNull ?: x.content
        }
    }
}
/**
 * Runs [TourScript] steps against the controller and the demo ports. [kickoff] runs a PreMatch
 * `button` (MatchService.startMatch in the app, so the foreground service starts as in a real
 * Match); every mismatch with an `expect` is passed to [mismatch] and the script goes on.
 */
class TourRunner(
    private val script: TourScript,
    private val ctl: () -> MatchController,
    private val ports: DemoPorts,
    private val kickoff: () -> Unit,
    private val mismatch: (String) -> Unit,
) {
    var next = 0
        private set
    val done: Boolean get() = next >= script.steps.size
    /** Script time of the next step, or null at the end. */
    fun nextT(): Long? = script.steps.getOrNull(next)?.t
    /** Runs the next step at its `t`; returns it. */
    fun step(): TourScript.Step {
        val s = script.steps[next++]
        ports.time.advanceTo(s.t)
        val r = s.doName?.let { act(it, s.o) }
        s.expect?.let { check("step ${s.index}${s.note?.let { n -> " ($n)" } ?: ""}", it, r) }
        return s
    }
    fun runAll() { while (!done) step() }
    fun checkFinal() { script.final?.let { check("final", it, null) } }
    private fun act(d: String, o: JsonObject): Any? {
        val c = ctl()
        fun b(k: String) = o.getValue(k).jsonPrimitive.booleanOrNull ?: error("$d: $k")
        return when (d) {
            "button" -> if (c.getState() == MatchState.Id.PRE_MATCH) kickoff() else c.onButton()
            "resumeTap" -> c.onResumeTapped()
            "stopTap" -> c.onStopTapped()
            "endHalfConfirmed" -> c.onEndHalfConfirmed()
            "endMatchConfirmed" -> c.onEndMatchConfirmed()
            "fullTimeEndMatch" -> c.onFullTimeEndMatch()
            "extraTime" -> c.onExtraTimeChosen()
            "penalties" -> c.onPenaltiesChosen()
            "kick" -> c.onKick(b("home"), b("scored"))
            "undoKick" -> c.onUndoKick()
            "endShootoutConfirmed" -> c.onEndShootoutConfirmed()
            "summaryDone" -> c.onSummaryDone()
            "save" -> c.onSaveChosen()
            "discardConfirmed" -> c.onDiscardConfirmed()
            "resume" -> c.onResumeChosen()
            "goal" -> c.onGoal(b("home"))
            "undoGoal" -> c.onUndoGoal()
            "lock" -> c.setLocked(b("on"))
            "tick" -> c.tick()
            "setting" -> {
                val v = TourScript.arg(o["value"])
                when ((o["key"] as JsonPrimitive).content) {
                    "halfLen" -> c.applyHalfLength(v)
                    "etLen" -> c.applyEtLength(v)
                    "numPeriods" -> c.applyNumPeriods(v)
                    "position" -> c.applyPosition(v)
                    "knockout" -> c.applyKnockout(v)
                    "scoreOn" -> c.applyScoreEnabled(v)
                    "clockDown" -> c.applyClockDown(v)
                    else -> error("unknown setting")
                }
            }
            else -> error("unknown do $d")
        }
    }
    private fun check(where: String, e: JsonObject, ret: Any?) {
        val c = ctl()
        fun eq(k: String, want: Any?, got: Any?) { if (want != got) mismatch("$where: $k expected $want, got $got") }
        fun long(n: JsonElement) = (n as? JsonPrimitive)?.longOrNull
        fun bool(n: JsonElement) = (n as JsonPrimitive).booleanOrNull
        fun str(n: JsonElement) = (n as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
        for ((k, v) in e) when (k) {
            "state" -> eq(k, str(v), c.getState().name)
            "period" -> eq(k, long(v), c.getPeriod().toLong())
            "endReason" -> eq(k, str(v), c.endReason()?.name)
            "breakKind" -> eq(k, str(v), c.breakKind().name)
            "clockMs" -> eq(k, long(v), c.clockMs())
            "stoppageMs" -> eq(k, long(v), c.stoppageMs())
            "halftimeMs" -> eq(k, long(v), c.halftimeMs())
            "totalPlayingMs" -> eq(k, long(v), c.totalPlayingMs())
            "alertCount" -> eq(k, long(v), c.alertCount().toLong())
            "decidedCount" -> eq(k, long(v), c.decidedCount().toLong())
            "home" -> eq(k, long(v), c.homeScore()?.toLong())
            "away" -> eq(k, long(v), c.awayScore()?.toLong())
            "endHalfDue" -> eq(k, bool(v), c.endHalfDue())
            "isLastPeriod" -> eq(k, bool(v), c.isLastPeriod())
            "offersExtraTime" -> eq(k, bool(v), c.offersExtraTime())
            "locked" -> eq(k, bool(v), c.isLocked())
            "gps" -> eq(k, str(v) == "on", ports.gps.enabled)
            "returns" -> eq(k, bool(v), ret)
            "alerts" -> for ((a, n) in v.jsonObject) {
                val got = when (a) {
                    "endOfHalf" -> ports.alertLog.endOfHalf
                    "goalTick" -> ports.alertLog.goalTick
                    "shootoutDecided" -> ports.alertLog.shootoutDecided
                    "sidelineOn" -> ports.alertLog.sidelineOn
                    else -> null
                }
                if (got != null) eq("alerts.$a", long(n), got.toLong())
            }
            "pens" -> {
                val sh = c.shootout()
                if (v is JsonNull) eq(k, null, sh?.let { "a Shootout" })
                else if (sh == null) eq(k, "a Shootout", null)
                else for ((p, n) in v.jsonObject) when (p) {
                    "home" -> eq("pens.home", long(n), sh.score(true).toLong())
                    "away" -> eq("pens.away", long(n), sh.score(false).toLong())
                    "homeKicks" -> eq("pens.homeKicks", long(n), sh.kicks(true).toLong())
                    "awayKicks" -> eq("pens.awayKicks", long(n), sh.kicks(false).toLong())
                }
            }
            "recorder" -> eq(k, v.jsonArray.map { (it as JsonPrimitive).content }, ports.demoRecorder.calls.toList())
            "facts" -> {
                val f = ports.demoRecorder.facts
                for ((p, n) in v.jsonObject) {
                    val got: Int? = when (p) {
                        "halfLen" -> f?.halfLen
                        "numPeriods" -> f?.numPeriods
                        "position" -> f?.position
                        "home" -> f?.home
                        "away" -> f?.away
                        "etLen" -> f?.etLen
                        "penHome" -> f?.penHome
                        "penAway" -> f?.penAway
                        else -> continue
                    }
                    eq("facts.$p", long(n), got?.toLong())
                }
            }
            else -> Unit // periodStats and other keys: covered by the Core vector runner
        }
    }
}
