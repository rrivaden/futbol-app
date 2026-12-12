import Foundation

/// The validator's result (a named type, to avoid `Swift.Result`).
public enum MatchRecordValidation: Equatable, Sendable {
    case valid
    /// `rule` is the stable name of the first failing rule of docs/match-record.md.
    case invalid(rule: String)
}

/// Validation rules 1..41 of `docs/match-record.md`. Rule 1 (`size`) is checked on the bytes,
/// then the bytes are parsed with the strict `JSONValue` parser (a failure, invalid UTF-8 or a
/// non-object is rule 2, `json`). The tree is walked through rules 3..41 in order, and the first
/// failing rule name is the result. Unknown keys are ignored at every level, an optional key
/// whose value is `null` counts as absent, and a value of the wrong type fails the rule of that
/// field. "Integer" has the JSON Schema meaning, so an integral value written as `1.0` passes.
public enum MatchRecordValidator {
    public static let maxBytes = 4_194_304
    public static let epochMin: Int64 = 1_577_836_800_000
    public static let epochMax: Int64 = 4_102_444_800_000
    public static let maxMatchMs: Int64 = 21_600_000
    public static let maxItems = 30_000
    public static let maxKicksPerTeam = 30

    /// Stable rule names in number order (index 0 is rule 1).
    public static let rules: [String] = [
        "size", "json", "schema", "id", "app", "app-version", "start-epoch", "end-epoch",
        "end-after-start", "match-length", "end-reason", "end-reason-import", "import-id",
        "import-forbidden", "settings", "settings-et-len", "periods", "period-number",
        "period-duration", "period-stoppage", "period-split", "period-order", "totals",
        "stats-range", "stats-hr-order", "score", "score-presence", "shootout",
        "shootout-kicks-max", "shootout-kicks-required", "shootout-kicks-count", "route",
        "route-item", "route-lat-lon", "route-accuracy", "route-accuracy-null", "route-speed",
        "route-time", "hr", "hr-item", "hr-time",
    ]

    public static let endReasons: Set<String> = ["STOPPED", "FINISHED", "ENDED_AT_HALFTIME", "ENDED_AT_SHOOTOUT", "LOST"]
    static let apps: Set<String> = Set(MatchRecord.App.allCases.map(\.rawValue))

    public static func validate(_ data: Data) -> MatchRecordValidation {
        if data.count > maxBytes { return .invalid(rule: "size") }
        guard let tree = try? JSONValue.parse(data), tree.objectValue != nil else { return .invalid(rule: "json") }
        if let rule = validateTree(tree) { return .invalid(rule: rule) }
        return .valid
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func validateTree(_ o: JSONValue) -> String? {
        // 3..10: identity and times.
        if o["schema"].int != 1 { return "schema" }
        guard let id = o["id"]?.stringValue, isUuid(id) else { return "id" }
        guard let app = o["app"]?.stringValue, apps.contains(app) else { return "app" }
        let watch = app != MatchRecord.App.garmin.rawValue
        if !o["appVersion"].absent {
            guard let s = o["appVersion"]?.stringValue, !s.isEmpty, s.unicodeScalars.count <= 64 else { return "app-version" }
        }
        guard let start = o["startEpochMs"].int, inEpoch(start) else { return "start-epoch" }
        guard let end = o["endEpochMs"].int, inEpoch(end) else { return "end-epoch" }
        if end < start { return "end-after-start" }
        if end - start > maxMatchMs { return "match-length" }
        // 11..14: endReason and import.
        if o["endReason"].absent {
            if watch { return "end-reason" }
        } else {
            guard let s = o["endReason"]?.stringValue, endReasons.contains(s) else { return "end-reason" }
            if !watch { return "end-reason-import" }
        }
        if o["import"].absent {
            if !watch { return "import-id" }
        } else {
            guard let io = o["import"], io.objectValue != nil, let f = io["fitActivityId"]?.stringValue,
                  !f.isEmpty, f.unicodeScalars.count <= 100 else { return "import-id" }
            if watch { return "import-forbidden" }
        }
        // 15..16: settings.
        guard let st = o["settings"], st.objectValue != nil else { return "settings" }
        guard let halfLen = st["halfLen"].int, (1...60).contains(halfLen) else { return "settings" }
        if st["numPeriods"].int != 2 { return "settings" }
        guard let etLen = st["etLen"].int, (1...60).contains(etLen) else { return "settings" }
        if st["knockoutAtKickoff"]?.boolValue == nil { return "settings" }
        guard let scoreOn = st["scoreOn"]?.boolValue else { return "settings" }
        guard let position = st["position"].int, (0...4).contains(position) else { return "settings" }
        if etLen > halfLen { return "settings-et-len" }
        // 17..22: periods.
        guard let pa = o["periods"]?.arrayValue, (1...4).contains(pa.count) else { return "periods" }
        var periods: [[String: Int64]] = []
        for e in pa {
            guard e.objectValue != nil, let n = e["period"].int else { return "periods" }
            var p: [String: Int64] = ["period": n]
            for k in ["kickoffEpochMs", "endEpochMs"] {
                guard let v = e[k].int, inEpoch(v) else { return "periods" }
                p[k] = v
            }
            for k in ["durationMs", "stoppageMs", "playingMs", "sidelineMs"] {
                guard let v = e[k].int, v >= 0 else { return "periods" }
                p[k] = v
            }
            periods.append(p)
        }
        func l(_ p: [String: Int64], _ k: String) -> Int64 { p[k] ?? 0 }
        for (i, p) in periods.enumerated() where l(p, "period") != Int64(i + 1) { return "period-number" }
        if periods.contains(where: { l($0, "durationMs") > maxMatchMs }) { return "period-duration" }
        if periods.contains(where: { l($0, "stoppageMs") > l($0, "durationMs") }) { return "period-stoppage" }
        if periods.contains(where: { l($0, "playingMs") + l($0, "sidelineMs") > l($0, "durationMs") + 1000 }) {
            return "period-split"
        }
        var prevEnd = start
        for p in periods {
            let k = l(p, "kickoffEpochMs")
            let e = l(p, "endEpochMs")
            if k < prevEnd || e < k { return "period-order" }
            prevEnd = e
        }
        if prevEnd > end { return "period-order" }
        // 23..25: totals and stats.
        guard let totals = o["totals"], totals.objectValue != nil else { return "totals" }
        for k in ["playingMs", "sidelineMs", "elapsedMs"] {
            guard let v = totals[k].int, v >= 0 else { return "totals" }
        }
        let statNodes = pa + [totals]
        for (i, n) in statNodes.enumerated() where !statsInRange(n, isTotals: i == statNodes.count - 1) {
            return "stats-range"
        }
        for n in statNodes {
            if let a = n["avgHr"].int, let m = n["maxHr"].int, a > m { return "stats-hr-order" }
        }
        // 26..27: score.
        let score = o["score"]
        if !score.absent {
            guard let so = score, so.objectValue != nil else { return "score" }
            for k in ["home", "away"] {
                guard let v = so[k].int, (0...255).contains(v) else { return "score" }
            }
        }
        if score.absent == scoreOn { return "score-presence" }
        // 28..31: shootout.
        let sh = o["shootout"]
        if !sh.absent {
            guard let so = sh, so.objectValue != nil, let home = so["home"].int, (0...30).contains(home),
                  let away = so["away"].int, (0...30).contains(away) else { return "shootout" }
            var kicks: [(Bool, Bool)]?
            if !so["kicks"].absent {
                guard let ka = so["kicks"]?.arrayValue else { return "shootout" }
                var list: [(Bool, Bool)] = []
                for k in ka {
                    guard k.objectValue != nil, let h = k["home"]?.boolValue, let s = k["scored"]?.boolValue else {
                        return "shootout"
                    }
                    list.append((h, s))
                }
                kicks = list
            }
            if let kicks {
                if kicks.filter({ $0.0 }).count > maxKicksPerTeam || kicks.filter({ !$0.0 }).count > maxKicksPerTeam {
                    return "shootout-kicks-max"
                }
            }
            if watch && kicks == nil { return "shootout-kicks-required" }
            if let kicks {
                let h = Int64(kicks.filter { $0.0 && $0.1 }.count)
                let a = Int64(kicks.filter { !$0.0 && $0.1 }.count)
                if h != home || a != away { return "shootout-kicks-count" }
            }
        }
        // 32..38: route.
        guard let route = o["route"]?.arrayValue, route.count <= maxItems else { return "route" }
        var items: [[JSONValue]] = []
        for e in route {
            guard let a = e.arrayValue, a.count == 5, a[0].int != nil, a[1].num != nil, a[2].num != nil else {
                return "route-item"
            }
            if !a[3].isNull && a[3].num == nil { return "route-item" }
            if !a[4].isNull && a[4].num == nil { return "route-item" }
            items.append(a)
        }
        for a in items {
            let lat = a[1].num ?? 0
            let lon = a[2].num ?? 0
            if !(-90...90).contains(lat) || !(-180...180).contains(lon) { return "route-lat-lon" }
        }
        for a in items {
            if let acc = a[3].num, !(0...50).contains(acc) { return "route-accuracy" }
        }
        if watch && items.contains(where: { $0[3].isNull }) { return "route-accuracy-null" }
        for a in items {
            if let sp = a[4].num, !(0...15).contains(sp) { return "route-speed" }
        }
        if !timesOk(items.map { $0[0].int ?? 0 }, start, end) { return "route-time" }
        // 39..41: hr.
        guard let hr = o["hr"]?.arrayValue, hr.count <= maxItems else { return "hr" }
        var times: [Int64] = []
        for e in hr {
            guard let a = e.arrayValue, a.count == 2, let t = a[0].int, let bpm = a[1].int, (20...250).contains(bpm) else {
                return "hr-item"
            }
            times.append(t)
        }
        if !timesOk(times, start, end) { return "hr-time" }
        return nil
    }

    private static func inEpoch(_ v: Int64) -> Bool { v >= epochMin && v <= epochMax }

    private static func timesOk(_ times: [Int64], _ start: Int64, _ end: Int64) -> Bool {
        var prev = Int64.min
        for t in times {
            if t < start || t > end || t < prev { return false }
            prev = t
        }
        return true
    }

    private static func statsInRange(_ n: JSONValue, isTotals: Bool) -> Bool {
        func numIn(_ k: String, _ lo: Double, _ hi: Double) -> Bool {
            let e = n[k]
            if e.absent { return true }
            guard let v = e?.num else { return false }
            return v >= lo && v <= hi
        }
        func intIn(_ k: String, _ lo: Int64, _ hi: Int64) -> Bool {
            let e = n[k]
            if e.absent { return true }
            guard let v = e.int else { return false }
            return v >= lo && v <= hi
        }
        if !numIn("distanceM", 0, 50_000) { return false }
        if !intIn("avgHr", 20, 250) || !intIn("maxHr", 20, 250) { return false }
        if !numIn("maxSpeedMps", 0, 15) { return false }
        if isTotals && !numIn("calories", 0, 10_000) { return false }
        return true
    }

    /// 8-4-4-4-12 hex digits, either case (rule 4 says only "hex digits").
    private static func isUuid(_ s: String) -> Bool {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isHexDigit } }
    }
}

extension Optional where Wrapped == JSONValue {
    /// Absent or `null`.
    var absent: Bool {
        switch self {
        case .none: return true
        case .some(let v): return v.isNull
        }
    }

    /// An integral JSON number that fits Int64 (JSON Schema "integer").
    var int: Int64? { self?.numberValue?.integral }

    /// Any finite JSON number.
    var num: Double? { self?.numberValue?.double }
}

extension JSONValue {
    var int: Int64? { numberValue?.integral }
    var num: Double? { numberValue?.double }
}
