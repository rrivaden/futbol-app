import Foundation
@testable import FutbolCore

/// One prepared case: runs it and records mismatches.
typealias CaseRun = (Check) -> Void

/// Executors for the table kinds. Each one parses every case strictly first (`prepare` throws a
/// `VectorFormatError` for a malformed case, so the vector is reported as malformed), then runs
/// all cases and returns every mismatch as `<id> case <n> <what>: expected X got Y`. Argument
/// interpretation follows `tools/vectorgen/gen.mjs` `emitCase`.
enum TableExecutors {
    /// Default absolute tolerance for floating-point expectations (shared/vectors/README.md).
    static let defaultTol = 0.001

    static let swipeDirs: [String: Int] = [
        "up": InputPolicy.swipeUp, "right": InputPolicy.swipeRight, "down": InputPolicy.swipeDown, "left": InputPolicy.swipeLeft,
    ]

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        let cases = try v.top["cases"].arr(nonEmpty: true)
        let runs: [CaseRun] = try cases.map { c in
            switch v.kind {
            case "tap": return try tap(c)
            case "swipe": return try swipe(c)
            case "back": return try back(c)
            case "consumesUnmapped": return try consumesUnmapped(c)
            case "periods": return try periods(c)
            case "format": return try format(c)
            case "scoreLine": return try scoreLine(c)
            case "units": return try units(c)
            case "hrZones": return try hrZones(c)
            case "settingsLoad": return try settings(c, set: false)
            case "settingsSet": return try settings(c, set: true)
            case "shootout": return try shootout(c)
            default: throw c.fail("not a table kind: \(v.kind)")
            }
        }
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

    static func state(_ n: VectorNode) throws -> MatchState.Id {
        let s = try n.enumName(MatchState.Id.names)
        guard let id = MatchState.Id(garminName: s) else { throw n.fail("bad state") }
        return id
    }

    private static func tap(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(
            ["note", "state", "locked", "page", "x", "y", "w", "h", "scoreOn", "expect"],
            ["state", "locked", "page", "x", "y", "w", "h", "scoreOn", "expect"]
        )
        let st = try state(o["state"])
        let locked = try o["locked"].bool()
        let page = try o["page"].int()
        let x = try o["x"].int(), y = try o["y"].int(), w = try o["w"].int(), h = try o["h"].int()
        let scoreOn = try o["scoreOn"].bool()
        let want = try o["expect"].enumName(InputPolicy.Action.names)
        return { $0.eq("onTap", want, InputPolicy.onTap(st, locked: locked, page: page, x: x, y: y, w: w, h: h, scoreOn: scoreOn).garminName) }
    }

    private static func swipe(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "locked", "dir", "page", "pageCount", "expect"], ["locked", "dir", "page", "pageCount", "expect"])
        let locked = try o["locked"].bool()
        let dir = swipeDirs[try o["dir"].enumName(swipeDirs.keys.sorted())] ?? 0
        let page = try o["page"].int()
        let count = try o["pageCount"].int()
        let want = try o["expect"].int()
        return { $0.eq("onSwipe", want, InputPolicy.onSwipe(locked: locked, dir: dir, page: page, pageCount: count)) }
    }

    private static func back(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "locked", "state", "expect"], ["locked", "state", "expect"])
        let locked = try o["locked"].bool()
        let st = try state(o["state"])
        let want = try o["expect"].bool()
        return { $0.eq("onBack", want, InputPolicy.onBack(locked: locked, st)) }
    }

    private static func consumesUnmapped(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "state", "expect"], ["state", "expect"])
        let st = try state(o["state"])
        let want = try o["expect"].bool()
        return { $0.eq("consumesUnmapped", want, InputPolicy.consumesUnmapped(st)) }
    }

    private static func periods(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "p", "n", "halfMin", "etMin", "expect"], ["p", "n", "expect"])
        let p = try o["p"].int()
        let n = try o["n"].int()
        let e = try o["expect"].obj(["kind", "label", "isEt", "isLastRegulation", "isLastEt", "lengthMin", "breakKind", "endKind"])
        if e.keys.isEmpty { throw e.node.fail("expect has no keys") }
        var checks: [CaseRun] = []
        for (k, node) in e.entries() {
            switch k {
            case "kind":
                let w = try node.enumName(Periods.Kind.names)
                checks.append { $0.eq(k, w, Periods.kind(p, n).garminName) }
            case "label":
                let w = try node.str()
                checks.append { $0.eq(k, w, Periods.label(p, n)) }
            case "isEt":
                let w = try node.bool()
                checks.append { $0.eq(k, w, Periods.isEt(p, n)) }
            case "isLastRegulation":
                let w = try node.bool()
                checks.append { $0.eq(k, w, Periods.isLastRegulation(p, n)) }
            case "isLastEt":
                let w = try node.bool()
                checks.append { $0.eq(k, w, Periods.isLastEt(p, n)) }
            case "lengthMin":
                let w = try node.int()
                let half = try o["halfMin"].int()
                let et = try o["etMin"].int()
                checks.append { $0.eq(k, w, Periods.lengthMin(p, n, half, et)) }
            case "breakKind":
                let w = try node.enumName(Periods.BreakKind.names)
                checks.append { $0.eq(k, w, Periods.breakKind(p, n).garminName) }
            case "endKind":
                let w = try node.enumName(Periods.EndKind.names)
                checks.append { $0.eq(k, w, Periods.endKind(p, n).garminName) }
            default:
                throw node.fail("unreadable key \(k)")
            }
        }
        return { chk in checks.forEach { $0(chk) } }
    }

    private static func format(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "fn", "args", "expect"], ["fn", "args", "expect"])
        let fn = try o["fn"].enumName(["mmss", "displayClockMs", "isCountingDown", "plusMmss", "metric"])
        let a = try o["args"].arr()
        func arity(_ n: Int) throws {
            if a.count != n { throw try o["args"].fail("\(fn) takes \(n) arguments, got \(a.count)") }
        }
        let ex = try o["expect"]
        switch fn {
        case "mmss":
            try arity(1)
            let ms = try a[0].longOrNull()
            let w = try ex.str()
            return { $0.eq(fn, w, Format.mmss(ms)) }
        case "plusMmss":
            try arity(1)
            let ms = try a[0].long()
            let w = try ex.str()
            return { $0.eq(fn, w, Format.plusMmss(ms)) }
        case "displayClockMs":
            try arity(3)
            let cl = try a[0].long(), hm = try a[1].long(), cd = try a[2].bool()
            let w = try ex.long()
            return { $0.eq(fn, w, Format.displayClockMs(cl, hm, cd)) }
        case "isCountingDown":
            try arity(3)
            let cl = try a[0].long(), hm = try a[1].long(), cd = try a[2].bool()
            let w = try ex.bool()
            return { $0.eq(fn, w, Format.isCountingDown(cl, hm, cd)) }
        default:
            try arity(2)
            let d = try a[1].int()
            let w = try ex.str()
            // format.args: an integer that fits Int32 -> Int, larger -> Int64, a decimal -> Float
            // widened to Double (exact).
            let v = a[0]
            if v.isNull { return { $0.eq(fn, w, Format.metric(nil as Double?, decimals: d)) } }
            if v.isInteger {
                let n = try v.long()
                if n >= Int64(Int32.min) && n <= Int64(Int32.max) {
                    return { $0.eq(fn, w, Format.metric(Int(n), decimals: d)) }
                }
                return { $0.eq(fn, w, Format.metric(n, decimals: d)) }
            }
            let f = Double(Float(try v.double()))
            return { $0.eq(fn, w, Format.metric(f, decimals: d)) }
        }
    }

    private static func scoreLine(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "home", "away", "penHome", "penAway", "expect"], ["home", "away", "penHome", "penAway", "expect"])
        let h = try o["home"].intOrNull(), a = try o["away"].intOrNull()
        let ph = try o["penHome"].intOrNull(), pa = try o["penAway"].intOrNull()
        let w = try o["expect"].strOrNull()
        return { $0.eq("scoreLine", w, Format.scoreLine(h, a, ph, pa)) }
    }

    private static func units(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "fn", "value", "units", "tol", "expect"], ["fn", "value", "units", "expect"])
        let fn = try o["fn"].enumName(["distance", "speed"])
        let value = try o["value"].doubleOrNull()
        let u: UnitSystem = try o["units"].enumName(["metric", "statute"]) == "metric" ? .metric : .statute
        let tol = try o.opt("tol")?.double() ?? defaultTol
        let w = try o["expect"].doubleOrNull()
        return { $0.near(fn, w, fn == "distance" ? Units.distance(value, u) : Units.speed(value, u), tol) }
    }

    private static func hrZones(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "zones", "maxHr", "hr", "expect"], ["expect"])
        if o.has("zones") == o.has("maxHr") { throw c.fail("exactly one of zones and maxHr") }
        let e = try o["expect"].obj(["zone", "zones"])
        if e.keys.isEmpty { throw e.node.fail("expect has no keys") }
        let maxHr = try o.opt("maxHr")?.int()
        let zones: [Int]? = try o.opt("zones").flatMap { z in z.isNull ? nil : try z.arr().map { try $0.int() } }
        let wantZones: [Int]? = try e.opt("zones").flatMap { z in z.isNull ? nil : try z.arr().map { try $0.int() } }
        if e.has("zones") && maxHr == nil { throw try e["zones"].fail("expect.zones needs maxHr") }
        let hasZone = e.has("zone")
        let wantZone = try e.opt("zone")?.intOrNull()
        if hasZone != o.has("hr") { throw c.fail(hasZone ? "expect.zone needs hr" : "hr given without expect.zone") }
        let hr = try o.opt("hr")?.intOrNull()
        let hasZones = e.has("zones")
        return { chk in
            let bounds = maxHr.map { HrZones.fromMaxHr($0) } ?? zones
            if hasZones { chk.eq("fromMaxHr", wantZones, bounds) }
            if hasZone { chk.eq("zoneFor", wantZone, HrZones.zoneFor(hr, bounds)) }
        }
    }

    // MARK: settings

    static let settingKeys: Set<String> = ["halfLen", "numPeriods", "position", "scoreOn", "clockDown", "etLen", "knockout", "maxHr", "remindOff"]
    static let boolSettings: Set<String> = ["scoreOn", "clockDown", "knockout"]

    static func newCoreKey(_ n: VectorNode, _ k: String) throws -> String {
        if !settingKeys.contains(k) { throw n.fail("\"\(k)\" is not one of \(settingKeys.sorted().joined(separator: ", "))") }
        if k == "remindOff" { throw n.fail("remindOff is Garmin only (the new Cores have no recording reminder)") }
        return k
    }

    /// A setting value as a comparable string ("null", "true", "45").
    static func read(_ s: SettingsModel, _ k: String) -> String {
        switch k {
        case "halfLen": return "\(s.halfLength())"
        case "numPeriods": return "\(s.numPeriods())"
        case "position": return "\(s.position())"
        case "scoreOn": return "\(s.scoreEnabled())"
        case "clockDown": return "\(s.clockDown())"
        case "etLen": return "\(s.etLength())"
        case "knockout": return "\(s.knockout())"
        default: return s.maxHr().map { "\($0)" } ?? "null"
        }
    }

    static func values(_ n: VectorNode) throws -> [(String, String)] {
        try n.anyObj().entries().map { k, v in
            let key = try newCoreKey(v, k)
            if v.isNull { return (key, "null") }
            if boolSettings.contains(key) { return (key, "\(try v.bool())") }
            return (key, "\(try v.int())")
        }
    }

    static func writes(_ n: VectorNode) throws -> [String: Stored?] {
        var out: [String: Stored?] = [:]
        for (k, v) in try n.anyObj().entries() {
            _ = try newCoreKey(v, k)
            out[k] = .some(try v.stored())
        }
        return out
    }

    private static func settings(_ c: VectorNode, set: Bool) throws -> CaseRun {
        let o = set
            ? try c.obj(["note", "store", "key", "value", "minAllowed", "expect"], ["key", "value", "expect"])
            : try c.obj(["note", "store", "expect", "writes"], ["store", "expect"])
        var seed: [(String, Stored?)] = []
        if let s = o.opt("store") {
            for (k, n) in try s.anyObj().entries() {
                _ = try newCoreKey(n, k)
                seed.append((k, try n.stored()))
            }
        }
        let vals: [(String, String)]
        let wr: [String: Stored?]?
        var setter: ((SettingsModel) -> Bool)?
        var wantReturns = false
        if set {
            let key = try newCoreKey(o["key"], o["key"].str())
            let arg = try o["value"].stored()
            if (key == "numPeriods") != o.has("minAllowed") { throw c.fail("minAllowed is given only and always for numPeriods") }
            let minA = try o.opt("minAllowed")?.int() ?? 0
            switch key {
            case "halfLen": setter = { $0.setHalfLength(arg) }
            case "numPeriods": setter = { $0.setNumPeriods(arg, minA) }
            case "position": setter = { $0.setPosition(arg) }
            case "scoreOn": setter = { $0.setScoreEnabled(arg) }
            case "clockDown": setter = { $0.setClockDown(arg) }
            case "etLen": setter = { $0.setEtLength(arg) }
            case "knockout": setter = { $0.setKnockout(arg) }
            default: setter = { $0.setMaxHr(arg) }
            }
            let e = try o["expect"].obj(["returns", "values", "writes"], ["returns"])
            wantReturns = try e["returns"].bool()
            vals = try e.opt("values").map(values) ?? []
            wr = try e.opt("writes").map(writes)
        } else {
            vals = try values(o["expect"])
            wr = try o.opt("writes").map(writes)
        }
        let call = setter
        return { chk in
            let store = MemoryStore()
            for (k, v) in seed { if let v { store.data[k] = v } }
            var before = store.data
            var count0 = 0
            let s = SettingsModel(store)
            s.load()
            if let call {
                count0 = store.writeCount
                before = store.data
                chk.eq("returns", wantReturns, call(s))
            }
            for (k, w) in vals { chk.eq(k, w, read(s, k)) }
            if let wr { checkWrites(chk, wr, before, store, count0) }
        }
    }

    /// Compares the writes made since `count0` with `wr`: the count, each written value, and
    /// every other key unchanged from `before`.
    static func checkWrites(_ chk: Check, _ wr: [String: Stored?], _ before: [String: Stored], _ store: MemoryStore, _ count0: Int) {
        chk.eq("writes", wr.count, store.writeCount - count0)
        for k in Set(store.data.keys).union(wr.keys).sorted() {
            if let w = wr[k] {
                if store.data[k] == nil { chk.eq("store \(k)", "a write", "none") } else { chk.eq("store \(k)", w, store.data[k]) }
            } else {
                chk.eq("store \(k)", before[k], store.data[k])
            }
        }
    }

    // MARK: shootout

    private static func shootout(_ c: VectorNode) throws -> CaseRun {
        let o = try c.obj(["note", "ops", "expect"], ["ops", "expect"])
        var ops: [((Shootout) -> Bool, Bool?)] = []
        for n in try o["ops"].arr() {
            let op = try n.anyObj()["op"].enumName(["add", "undo"])
            if op == "add" {
                let x = try n.obj(["op", "home", "scored", "returns"], ["op", "home", "scored"])
                let h = try x["home"].bool(), sc = try x["scored"].bool()
                ops.append(({ $0.add(h, sc) }, try x.opt("returns")?.bool()))
            } else {
                let x = try n.obj(["op", "returns"], ["op"])
                ops.append(({ $0.undo() }, try x.opt("returns")?.bool()))
            }
        }
        let e = try o["expect"].obj(["home", "away", "homeKicks", "awayKicks", "size", "decided", "winner"])
        if e.keys.isEmpty { throw e.node.fail("expect has no keys") }
        var reads: [(String, String, (Shootout) -> String)] = []
        for (k, n) in e.entries() {
            switch k {
            case "home": reads.append((k, "\(try n.int())", { "\($0.score(true))" }))
            case "away": reads.append((k, "\(try n.int())", { "\($0.score(false))" }))
            case "homeKicks": reads.append((k, "\(try n.int())", { "\($0.kicks(true))" }))
            case "awayKicks": reads.append((k, "\(try n.int())", { "\($0.kicks(false))" }))
            case "size": reads.append((k, "\(try n.int())", { "\($0.size())" }))
            case "decided": reads.append((k, "\(try n.bool())", { "\($0.isDecided())" }))
            default: reads.append((k, try n.enumName(Shootout.Winner.names), { $0.winner().garminName }))
            }
        }
        return { chk in
            let s = Shootout()
            for (i, (call, ret)) in ops.enumerated() {
                let r = call(s)
                if let ret { chk.eq("ops[\(i)] returns", ret, r) }
            }
            for (k, w, get) in reads { chk.eq(k, w, get(s)) }
        }
    }
}
