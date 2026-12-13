import Foundation
@testable import FutbolCore

/// Executor for `settingsPush` table vectors (task 9.20; schema `case-settingsPush`). Port of
/// android/core/src/test/kotlin/futbol/core/vectors/SettingsPushExecutor.kt. Per case: decode the
/// message (`json` as UTF-8 or `base64` raw bytes) on the channel's codec and compare
/// `expect.decoded` (with exact value types) or `expect.rule`. With `apply`: seed a MemoryStore
/// from `store`, load `SettingsModel`, `onPush`, `onWatchChange` for each `watchChanged` key, then
/// `apply(model, .preMatch, journalEmpty: true)`; compare the listed `values`, `ignored` (as a
/// set) and the exact `writes` that apply made.
enum SettingsPushExecutor {
    private static let caseKeys: Set<String> = ["note", "channel", "json", "base64", "expect", "store", "watchChanged", "apply"]
    private static let pushKeys = SettingsPushCodec.pushKeys

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        let runs = try v.top["cases"].arr(nonEmpty: true).map(parseCase)
        return {
            var out: [String] = []
            for (i, r) in runs.enumerated() {
                let chk = Check("\(v.id) case \(i)")
                r(chk)
                out += chk.out
            }
            return out
        }
    }

    /// A decoded value as the codec keeps it: `.int` (`.long` beyond 32 bits), `.double`,
    /// `.text`, `.bool` or nil.
    private static func raw(_ n: VectorNode) throws -> Stored? {
        if n.isNull { return nil }
        if n.isBool { return .bool(try n.bool()) }
        if n.isString { return .text(try n.str()) }
        if n.isInteger { return Stored.integer(try n.long()) }
        if n.isNumber { return .double(try n.double()) }
        throw n.fail("a decoded value is a number, string, boolean or null; got \(n.describe())")
    }

    private static func typed(_ v: Stored?) -> String { v.map { "\($0)" } ?? "null" }

    private struct Want {
        var seq: Int64
        var values: [(String, Stored?)]
    }

    private static func parseCase(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(caseKeys, ["channel", "expect"])
        let push = try o["channel"].enumName(["push", "report"]) == "push"
        if o.has("json") == o.has("base64") { throw c.fail("exactly one of json and base64") }
        let bytes: Data
        if let j = o.opt("json") {
            bytes = Data(try j.str().utf8)
        } else {
            let b = try o["base64"]
            guard let d = Data(base64Encoded: try b.str()) else { throw b.fail("not base64") }
            bytes = d
        }
        let e = try o["expect"].obj(["decoded", "rule"])
        if e.has("decoded") == e.has("rule") { throw e.node.fail("exactly one of decoded and rule") }
        let wantRule = try e.opt("rule")?.str()
        let seqKey = push ? "seq" : "appliedSeq"
        var want: Want?
        if let d = e.opt("decoded") {
            let dobj = try d.obj(["kind", seqKey, "values"], ["kind", seqKey, "values"])
            _ = try dobj["kind"].enumName([push ? "push" : "report"])
            var values: [(String, Stored?)] = []
            for (k, n) in try dobj["values"].anyObj().entries() { values.append((k, try raw(n))) }
            want = Want(seq: try dobj[seqKey].long(), values: values)
        }
        let hasApply = o.has("apply") || o.has("store") || o.has("watchChanged")
        if hasApply && (!push || want == nil || !o.has("apply")) {
            throw c.fail("apply (with store and watchChanged) needs a push that decodes")
        }
        var seed: [(String, Stored)] = []
        if let s = o.opt("store") {
            for (k, n) in try s.anyObj().entries() {
                _ = try TableExecutors.newCoreKey(n, k)
                if let st = try n.stored() { seed.append((k, st)) }
            }
        }
        let watchChanged = try o.opt("watchChanged")?.arr().map { try $0.enumName(pushKeys) } ?? []
        let applyO = try o.opt("apply")?.obj(["values", "ignored", "writes"], ["values"])
        let wantValues = try applyO.map { try TableExecutors.values($0["values"]) }
        let wantIgnored = try applyO?.opt("ignored")?.arr().map { try $0.enumName(pushKeys) }
        let wantWrites = try applyO?.opt("writes").map(TableExecutors.writes)
        let wantSeq = want
        return { chk in
            let log = FakeLogger()
            var got: (seq: Int64, values: [String: Stored?])?
            var rule = "decoded"
            var decodedPush: SettingsPush?
            if push {
                switch SettingsPushCodec.decodePush(bytes, log) {
                case .ok(let p):
                    got = (p.seq, p.values)
                    decodedPush = p
                case .rejected(let r): rule = r
                }
            } else {
                switch SettingsPushCodec.decodeReport(bytes, log) {
                case .ok(let r): got = (r.appliedSeq, r.values)
                case .rejected(let r): rule = r
                }
            }
            if let wantRule { chk.eq("rule", wantRule, rule) }
            if let w = wantSeq {
                if let g = got {
                    chk.eq(seqKey, w.seq, g.seq)
                    chk.eq("values.keys", w.values.map(\.0).sorted(), g.values.keys.sorted())
                    for (k, wv) in w.values {
                        if let gv = g.values[k] { chk.eq("values.\(k)", typed(wv), typed(gv)) }
                    }
                } else {
                    chk.eq("decoded", "a message", "rule \(rule)")
                }
            }
            if let wantValues, let p = decodedPush {
                let store = MemoryStore()
                for (k, v) in seed { store.data[k] = v }
                let model = SettingsModel(store)
                model.load()
                let before = store.data
                let count0 = store.writeCount
                let ps = PendingSettings(log)
                ps.onPush(p)
                for k in watchChanged { ps.onWatchChange(k) }
                let applied = ps.apply(model, .preMatch, journalEmpty: true)
                if applied == nil { chk.eq("apply", "applied", "null") }
                for (k, w) in wantValues { chk.eq(k, w, TableExecutors.read(model, k)) }
                if let wantIgnored { chk.eq("ignored", Set(wantIgnored), applied?.ignored) }
                if let wantWrites { TableExecutors.checkWrites(chk, wantWrites, before, store, count0) }
            }
        }
    }
}
