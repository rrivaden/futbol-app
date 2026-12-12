import Foundation
@testable import FutbolCore

/// Executor for `present` vectors (shared/vectors/README.md "Table kinds"). Each case reaches a
/// controller state with the match step vocabulary (store seed, then steps), builds the named
/// presenter model and compares `expect` with its `presentFields()`:
/// - only the given fields; a field the model does not have fails with the model's field list;
/// - texts exactly; enums by their vector name; a JSON integer against an integer field exactly,
///   a number against a Double within 0.001;
/// - a nested object compares only its given keys; the key `type` is reserved at every level and
///   compares with the variant name (`TotalsPage`, `PeriodPage`, `Scoreboard`, `FullTime`,
///   `ScoreLine`); on a value without variants a `type` key fails the case;
/// - JSON `null` matches only `PresentValue.null`;
/// - an array compares the length and every item; `{"size": n, "<index>": item}` compares a
///   list's length and the given items; `{"isNull": true}`, alone, means the builder returns nil.
enum PresentExecutor {
    static let caseKeys: Set<String> = ["note", "store", "steps", "model", "args", "expect"]
    static let argKeys: Set<String> = ["page", "menu", "distUnits", "speedUnits", "zones", "unsyncedCount"]
    static let models: Set<String> = [
        "PreMatchModel", "DataPageModel", "SidelineModel", "BreakModel", "ShootoutModel", "SummaryModel",
        "MenuModel", "ActionBarModel", "HealthNotes", "OverlayEvents", "LiveViewModel",
    ]
    static let menus: Set<String> = [
        "matchMenu", "halfPrompt", "fullTimeDecision", "saveMenu", "settings", "halfLengthChoices",
        "etLengthChoices", "positionChoices",
    ]

    /// A built model: nil (builder returned nil) or a value with fields.
    typealias Built = PresentValue?

    struct Case {
        var seed: [(String, Stored)]
        var steps: [MatchExecutor.Step]
        var build: (VectorRig) -> Result<Built, ExecError>
        var expect: VectorNode
    }

    struct ExecError: Error {
        var msg: String
    }

    static func prepare(_ v: VectorLoader.Loaded) throws -> () -> [String] {
        let cases = try v.top["cases"].arr(nonEmpty: true).map(parseCase)
        return {
            var out: [String] = []
            for (i, cs) in cases.enumerated() {
                let place = "\(v.id) case \(i)"
                let rig = VectorRig(cs.seed)
                if !MatchExecutor.runSteps(rig, cs.steps, place, &out) { continue }
                let chk = Check(place)
                switch cs.build(rig) {
                case .failure(let e):
                    chk.add("\(place) \(e.msg)")
                case .success(let model):
                    do {
                        let e = try cs.expect.anyObj()
                        if e.has("isNull") {
                            if model != nil { chk.eq("model", nil as String?, "a model") }
                        } else if let model {
                            try compare("", cs.expect, model, chk)
                        } else {
                            chk.eq("model", "a model", nil)
                        }
                    } catch {
                        chk.add("\(place) malformed expect: \(error)")
                    }
                }
                out += chk.out
            }
            return out
        }
    }

    private static func parseCase(_ n: VectorNode) throws -> Case {
        let o = try n.obj(caseKeys, ["model", "expect"])
        let seed = try MatchExecutor.seed(o.opt("store"))
        let steps = try MatchExecutor.steps(o.opt("steps"))
        let model = try o["model"].enumName(models.sorted())
        if model == "HealthNotes" { throw try o["model"].fail("HealthNotes is Android only") }
        if model == "OverlayEvents" || model == "LiveViewModel" { throw try o["model"].fail("model \(model) has no present executor") }
        let a = try o.opt("args")?.obj(argKeys)
        let page = try a?.opt("page")?.int()
        let menu = try a?.opt("menu")?.enumName(menus.sorted())
        func units(_ k: String) throws -> UnitSystem? {
            guard let u = a?.opt(k) else { return nil }
            return try u.enumName(["metric", "statute"]) == "metric" ? .metric : .statute
        }
        let dist = try units("distUnits") ?? .metric
        let speed = try units("speedUnits") ?? dist
        // `zones` is an array of integers passed as is; absent means nil (no zone).
        let zones = try a?.opt("zones")?.arr().map { try $0.int() }
        let unsynced = try a?.opt("unsyncedCount")?.int() ?? 0
        let allowed: Set<String>
        switch model {
        case "DataPageModel": allowed = ["page", "distUnits", "speedUnits", "zones"]
        case "SummaryModel": allowed = ["page", "distUnits", "speedUnits"]
        case "MenuModel": allowed = ["menu"]
        case "PreMatchModel": allowed = ["unsyncedCount"]
        case "BreakModel": allowed = ["distUnits"]
        default: allowed = []
        }
        if let a, let bad = a.keys.first(where: { !allowed.contains($0) }) {
            throw try a[bad].fail("arg \"\(bad)\" is not used by \(model)")
        }
        if (model == "DataPageModel" || model == "SummaryModel") && page == nil { throw n.fail("\(model) needs args.page") }
        if model == "DataPageModel", let p = page, p != 0 && p != 1 {
            throw try (a?["page"] ?? n).fail("DataPageModel page is 0 or 1")
        }
        if model == "MenuModel" && menu == nil { throw n.fail("MenuModel needs args.menu") }
        let expect = try o["expect"]
        let eo = try expect.anyObj()
        if eo.keys.isEmpty { throw expect.fail("expect has no keys") }
        if eo.has("isNull"), try eo.keys.count != 1 || !eo["isNull"].bool() {
            throw expect.fail("isNull stands alone and is true")
        }
        func obj(_ f: PresentFields?, _ type: String? = nil) -> Built {
            f.map { .object(type: type, fields: $0.presentFields()) }
        }
        let build: (VectorRig) -> Result<Built, ExecError>
        switch model {
        case "PreMatchModel": build = { .success(obj(PreMatchModel.build($0.ctl, $0.settings, unsyncedCount: unsynced))) }
        case "DataPageModel":
            build = { r in
                let m = DataPageModel.build(r.ctl, r.settings, distUnits: dist, speedUnits: speed, zones: zones)
                return .success(page == 0 ? obj(m.primary) : obj(m.secondary))
            }
        case "SidelineModel": build = { .success(obj(SidelineModel.build($0.ctl, $0.settings))) }
        case "BreakModel": build = { .success(obj(BreakModel.build($0.ctl, distUnits: dist))) }
        case "ShootoutModel": build = { .success(obj(ShootoutModel.build($0.ctl))) }
        case "SummaryModel":
            build = { r in
                let pages = SummaryModel.build(r.ctl, r.settings, distUnits: dist, speedUnits: speed).pages
                let p = page ?? 0
                guard p >= 0 && p < pages.count else {
                    return .failure(ExecError(msg: "Summary has \(pages.count) page(s), no page \(p)"))
                }
                return .success(obj(pages[p], pages[p].variantName))
            }
        case "ActionBarModel": build = { .success(obj(ActionBarModel.build($0.ctl))) }
        default:
            switch menu {
            case "matchMenu": build = { .success(obj(MenuModel.matchMenu($0.ctl, $0.settings))) }
            case "halfPrompt": build = { .success(obj(MenuModel.halfPrompt($0.ctl))) }
            case "fullTimeDecision": build = { .success(obj(MenuModel.fullTimeDecision($0.ctl))) }
            case "saveMenu": build = { .success(obj(MenuModel.saveMenu($0.ctl))) }
            case "settings": build = { .success(obj(MenuModel.settings($0.ctl, $0.settings))) }
            case "halfLengthChoices": build = { .success(obj(MenuModel.halfLengthChoices($0.settings))) }
            case "etLengthChoices": build = { .success(obj(MenuModel.etLengthChoices($0.settings))) }
            default: build = { .success(obj(MenuModel.positionChoices($0.settings))) }
            }
        }
        return Case(seed: seed, steps: steps, build: build, expect: expect)
    }

    static func show(_ v: PresentValue) -> String {
        switch v {
        case .text(let s): return "\"\(s)\""
        case .int(let i): return "\(i)"
        case .double(let d): return "\(d)"
        case .bool(let b): return "\(b)"
        case .name(let n): return n
        case .list(let l): return "list of \(l.count)"
        case .object(let t, _): return t.map { "a \($0)" } ?? "an object"
        case .null: return "null"
        }
    }

    static func compare(_ path: String, _ want: VectorNode, _ got: PresentValue, _ c: Check) throws {
        func label(_ k: String) -> String { path.isEmpty ? k : "\(path).\(k)" }
        if want.isNull {
            if got != .null { c.eq(path, "null", show(got)) }
            return
        }
        switch want.value {
        case .array:
            let items = try want.arr()
            guard case .list(let l) = got else { return c.eq(path, "a list", show(got)) }
            c.eq("\(path).size", items.count, l.count)
            if l.count == items.count {
                for (i, n) in items.enumerated() { try compare("\(path)[\(i)]", n, l[i], c) }
            }
        case .object:
            let o = try want.anyObj()
            switch got {
            case .list(let l):
                for (k, n) in o.entries() {
                    if k == "size" {
                        c.eq("\(path).size", try n.long(), Int64(l.count))
                    } else {
                        guard let i = Int(k) else { throw n.fail("a list expectation has keys size and item indexes, got \"\(k)\"") }
                        if i < 0 || i >= l.count { c.eq("\(path)[\(i)]", "an item", "list of \(l.count)") } else { try compare("\(path)[\(i)]", n, l[i], c) }
                    }
                }
            case .object(let type, let fields):
                for (k, n) in o.entries() {
                    if k == "type" {
                        let w = try n.str()
                        guard let type else {
                            c.eq(label(k), w, "no variant (type is only for the Summary page and header variants)")
                            continue
                        }
                        c.eq(label(k), w, type)
                    } else if let f = fields[k] {
                        try compare(label(k), n, f, c)
                    } else {
                        c.eq(label(k), "a field", "no such field (has \(fields.keys.sorted().joined(separator: ", ")))")
                    }
                }
            default:
                c.eq(path, "an object", show(got))
            }
        case .string(let s):
            switch got {
            case .text(let t), .name(let t): c.eq(path, s, t)
            default: c.eq(path, "\"\(s)\"", show(got))
            }
        case .bool(let b):
            if case .bool(let g) = got { c.eq(path, b, g) } else { c.eq(path, "\(b)", show(got)) }
        case .number(let n):
            switch got {
            case .double(let d):
                let w = try want.double()
                if abs(w - d) > TableExecutors.defaultTol { c.eq(path, w, d) }
            case .int(let i):
                if n.isIntegerLiteral { c.eq(path, try want.long(), i) } else { c.eq(path, try want.double(), Double(i)) }
            default:
                c.eq(path, n.literal, show(got))
            }
        case .null:
            break
        }
    }
}
