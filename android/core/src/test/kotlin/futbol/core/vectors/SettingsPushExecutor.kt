package futbol.core.vectors

import futbol.core.MatchState
import futbol.core.SettingsModel
import futbol.core.Stored
import futbol.core.settings.PendingSettings
import futbol.core.settings.SettingsPush
import futbol.core.settings.SettingsPushCodec
import futbol.core.settings.SettingsPushCodec.Decoded
import futbol.core.testfakes.FakeLogger
import futbol.core.testfakes.FakeStore
import java.util.Base64

/**
 * Executor for `settingsPush` table vectors (task 6.21; schema `case-settingsPush`). Per case:
 * decode the message (`json` as UTF-8 or `base64` raw bytes) on the channel's codec and compare
 * `expect.decoded` (with exact value types) or `expect.rule`. With `apply`: seed a FakeStore from
 * `store`, load `SettingsModel`, `onPush`, `onWatchChange` for each `watchChanged` key, then
 * `apply(model, PRE_MATCH, journalEmpty = true)`; compare the listed `values`, `ignored` (as a
 * set) and the exact `writes` that apply made.
 */
object SettingsPushExecutor {
    private val CASE = setOf("note", "channel", "json", "base64", "expect", "store", "watchChanged", "apply")
    private val PUSH_KEYS = SettingsPushCodec.PUSH_KEYS.toSet()

    fun prepare(v: VectorLoader.Loaded): () -> List<String> {
        val runs = v.top["cases"].arr(nonEmpty = true).map { parseCase(it) }
        return {
            val out = ArrayList<String>()
            runs.forEachIndexed { i, r -> val chk = TableExecutors.Check("${v.id} case $i", out); chk.guard { r(chk) } }
            out
        }
    }

    /** A decoded value as the codec keeps it: Int (Long beyond 32 bits), Double, String, Boolean or null. */
    private fun Node.raw(): Any? = when {
        isNull -> null
        isBool -> bool()
        isString -> str()
        isInteger -> long().let { if (it in Int.MIN_VALUE..Int.MAX_VALUE) it.toInt() else it }
        isNumber -> double()
        else -> fail("a decoded value is a number, string, boolean or null; got ${describe()}")
    }

    private fun typed(v: Any?): String = if (v == null) "null" else "$v (${v::class.simpleName})"

    private fun parseCase(c: Node): (TableExecutors.Check) -> Unit {
        val o = c.obj(CASE, setOf("channel", "expect"))
        val push = o["channel"].enumName(listOf("push", "report")) == "push"
        if (o.has("json") == o.has("base64")) c.fail("exactly one of json and base64")
        val bytes = o.opt("json")?.str()?.toByteArray(Charsets.UTF_8)
            ?: Base64.getDecoder().decode(o["base64"].str())
        val e = o["expect"].obj(setOf("decoded", "rule"))
        if (e.has("decoded") == e.has("rule")) e.node.fail("exactly one of decoded and rule")
        val wantRule = e.opt("rule")?.str()
        val seqKey = if (push) "seq" else "appliedSeq"
        val want: Triple<String, Long, Map<String, Any?>>? = e.opt("decoded")?.let { d ->
            val dobj = d.obj(setOf("kind", seqKey, "values"), setOf("kind", seqKey, "values"))
            val kind = dobj["kind"].enumName(listOf(if (push) "push" else "report"))
            val values = LinkedHashMap<String, Any?>()
            for ((k, n) in dobj["values"].anyObj().entries()) values[k] = n.raw()
            Triple(kind, dobj[seqKey].long(), values)
        }
        val hasApply = o.has("apply") || o.has("store") || o.has("watchChanged")
        if (hasApply && (!push || want == null || !o.has("apply"))) c.fail("apply (with store and watchChanged) needs a push that decodes")
        val seed: Map<String, Stored> = o.opt("store")?.anyObj()?.entries()?.mapNotNull { (k, n) ->
            with(TableExecutors) {
                Node(n.file, n.pointer, kotlinx.serialization.json.JsonPrimitive(k)).newCoreKey()
                n.stored()?.let { k to it }
            }
        }?.toMap() ?: emptyMap()
        val watchChanged = o.opt("watchChanged")?.arr()?.map { it.enumName(PUSH_KEYS) } ?: emptyList()
        val applyO = o.opt("apply")?.obj(setOf("values", "ignored", "writes"), setOf("values"))
        val wantValues = applyO?.let { a -> with(TableExecutors) { a["values"].values() } }
        val wantIgnored = applyO?.opt("ignored")?.arr()?.map { it.enumName(PUSH_KEYS) }?.toSet()
        val wantWrites = applyO?.opt("writes")?.let { w -> with(TableExecutors) { w.writes() } }

        return { chk ->
            val log = FakeLogger()
            val got = if (push) SettingsPushCodec.decodePush(bytes, log) else SettingsPushCodec.decodeReport(bytes, log)
            if (wantRule != null) chk.eq("rule", wantRule, (got as? Decoded.Rejected)?.rule ?: "decoded")
            if (want != null) {
                when (got) {
                    is Decoded.Rejected -> chk.eq("decoded", "a message", "rule ${got.rule}")
                    is Decoded.Ok -> {
                        val (seq, values) = when (val m = got.msg) {
                            is SettingsPush -> m.seq to m.values
                            is futbol.core.settings.SettingsReport -> m.appliedSeq to m.values
                            else -> error("unexpected message")
                        }
                        chk.eq(seqKey, want.second, seq)
                        chk.eq("values.keys", want.third.keys.sorted(), values.keys.sorted())
                        for ((k, w) in want.third) if (k in values) chk.eq("values.$k", typed(w), typed(values[k]))
                    }
                }
            }
            if (applyO != null && got is Decoded.Ok) {
                val p = got.msg as SettingsPush
                val store = FakeStore().also { it.data.putAll(seed) }
                val model = SettingsModel(store).also { it.load() }
                val before = store.data.toMap()
                val count0 = store.writeCount
                val ps = PendingSettings(log)
                ps.onPush(p)
                watchChanged.forEach { ps.onWatchChange(it) }
                val applied = ps.apply(model, MatchState.Id.PRE_MATCH, true)
                if (applied == null) chk.eq("apply", "applied", "null")
                for ((k, w) in wantValues!!) chk.eq(k, w, TableExecutors.read(model, k))
                if (wantIgnored != null) chk.eq("ignored", wantIgnored, applied?.ignored)
                if (wantWrites != null) TableExecutors.checkWrites(chk, wantWrites, before, store, count0)
            }
        }
    }
}
