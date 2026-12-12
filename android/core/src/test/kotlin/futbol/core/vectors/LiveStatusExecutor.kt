package futbol.core.vectors

import futbol.core.MatchState
import futbol.core.live.LiveScheduler
import futbol.core.live.LiveStatus
import futbol.core.live.LiveStatusBuilder
import futbol.core.live.LiveStatusCodec

/**
 * Executor for `liveStatus` table vectors (task 6.23; schema `case-liveStatus`, `liveStep`).
 * Per case: a new match Rig and [LiveScheduler]. Each step runs as a match step (time, metrics,
 * `do`, `expect`), then applies `lease` at `t`, then calls `poll(Snapshot.of(ctl), t)`. The
 * result is checked against `expectSend`. A send builds the status with [LiveStatusBuilder],
 * which must pass the [LiveStatusCodec] round trip; `expectStatus` compares the listed fields and
 * `expectAbsent` checks that `home`/`away` are absent.
 */
object LiveStatusExecutor {
    private val CASE = setOf("note", "store", "steps")
    private val LIVE = setOf("lease", "expectSend", "expectStatus", "expectAbsent")
    private val FIELDS = setOf(
        "schema", "seq", "state", "period", "clockMs", "clockRunning", "countDown", "periodLengthMs",
        "stoppageMs", "home", "away", "playingMs", "onPitch", "distanceM", "hr",
    )

    private class Live(val lease: Boolean?, val expectSend: Boolean?, val status: List<Pair<String, Node>>, val absent: List<String>)

    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        val cases = v.top["cases"].arr(nonEmpty = true).map { c ->
            val o = c.obj(CASE, setOf("steps"))
            val script = MatchExecutor.script(o.opt("store"), o["steps"], LIVE)
            val live = o["steps"].arr().map { parseLive(it) }
            script to live
        }
        return {
            val out = ArrayList<String>()
            cases.forEachIndexed { i, (script, live) -> runCase("${v.id} case $i", script, live, out) }
            out
        }
    }

    private fun parseLive(n: Node): Live {
        val o = n.anyObj()
        val lease = o.opt("lease")?.let { it.enumName(listOf("open", "close")) == "open" }
        val send = o.opt("expectSend")?.bool()
        val status = o.opt("expectStatus")?.obj(FIELDS)?.entries() ?: emptyList()
        if (o.opt("expectStatus") != null && status.isEmpty()) o["expectStatus"].fail("expectStatus has no keys")
        val absent = o.opt("expectAbsent")?.arr(nonEmpty = true)?.map { it.enumName(listOf("home", "away")) } ?: emptyList()
        if ((status.isNotEmpty() || absent.isNotEmpty()) && send != true) n.fail("expectStatus and expectAbsent need expectSend: true")
        for ((k, x) in status) checkField(k, x)
        return Live(lease, send, status, absent)
    }

    /** Parses each expected field once, so a mistyped value is reported as malformed. */
    private fun checkField(k: String, x: Node) {
        when (k) {
            "state" -> x.enumName(MatchState.Id.entries.map { it.name })
            "clockRunning", "countDown", "onPitch" -> x.bool()
            "distanceM" -> x.doubleOrNull()
            "hr" -> x.intOrNull()
            else -> x.long()
        }
    }

    private fun runCase(where: String, script: MatchExecutor.Script, live: List<Live>, out: MutableList<String>) {
        val sched = LiveScheduler()
        script.run(where, out) { i, rig, chk ->
            val l = live[i]
            val t = rig.time.nowMs()
            if (l.lease != null) sched.onLease(l.lease, t)
            val seq = sched.poll(LiveScheduler.Snapshot.of(rig.ctl), t)
            if (l.expectSend != null) chk.eq("send", l.expectSend, seq != null)
            if (seq == null) return@run
            val s = LiveStatusBuilder.build(rig.ctl, rig.settings, seq)
            val bytes = LiveStatusCodec.encode(s)
            chk.eq("round trip", LiveStatusCodec.Decoded.Ok(s), LiveStatusCodec.decode(bytes))
            for ((k, x) in l.status) compare(chk, k, x, s)
            val text = String(bytes)
            for (k in l.absent) {
                chk.eq("$k absent", null, if (k == "home") s.home else s.away)
                chk.eq("$k absent in JSON", false, text.contains("\"$k\":"))
            }
        }
    }

    private fun compare(chk: TableExecutors.Check, k: String, x: Node, s: LiveStatus) {
        val what = "status.$k"
        when (k) {
            "schema" -> chk.eq(what, x.long(), LiveStatus.SCHEMA.toLong())
            "seq" -> chk.eq(what, x.long(), s.seq)
            "state" -> chk.eq(what, x.str(), s.state.name)
            "period" -> chk.eq(what, x.long(), s.period.toLong())
            "clockMs" -> chk.eq(what, x.long(), s.clockMs)
            "clockRunning" -> chk.eq(what, x.bool(), s.clockRunning)
            "countDown" -> chk.eq(what, x.bool(), s.countDown)
            "periodLengthMs" -> chk.eq(what, x.long(), s.periodLengthMs)
            "stoppageMs" -> chk.eq(what, x.long(), s.stoppageMs)
            "home" -> chk.eq(what, x.long(), s.home?.toLong())
            "away" -> chk.eq(what, x.long(), s.away?.toLong())
            "playingMs" -> chk.eq(what, x.long(), s.playingMs)
            "onPitch" -> chk.eq(what, x.bool(), s.onPitch)
            "distanceM" -> chk.near(what, x.doubleOrNull(), s.distanceM, TableExecutors.DEFAULT_TOL)
            "hr" -> chk.eq(what, x.intOrNull()?.toLong(), s.hr?.toLong())
        }
    }
}
