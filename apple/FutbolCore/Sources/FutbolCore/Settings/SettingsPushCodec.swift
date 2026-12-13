import Foundation

/// UTF-8 JSON codec of `SettingsPush` and `SettingsReport` (design "Settings editing from the
/// phone", "Validation rules" row "Settings_Push and settings report"). Port of
/// android/core/src/main/kotlin/futbol/core/settings/SettingsPushCodec.kt.
///
/// Decode checks these rules in order; the first that fails is the result:
/// `size` (at most `maxBytes`), `utf8` (strict), `json` (also a root that is not an object),
/// `schema` (the integer 1), `kind` (`push` or `report`, matching the channel), `seq` or
/// `appliedSeq` (an integer in 0...`seqMax`), `values` (an object of scalar values; a report must
/// hold all 8 keys).
///
/// Unknown keys inside `values` are dropped with a D log (`numPeriods` counts as unknown in a
/// push). Unknown top-level keys are ignored. Values are kept raw through `JSONValue` (not
/// `Codable`, so `40`, `40.0`, `"40"` and `true` stay distinct): an integer literal becomes
/// `.int`, or `.long` beyond 32 bits; a number with a fraction or exponent becomes `.double`;
/// strings become `.text`, Booleans `.bool` and null nil. Logs name keys and rules, never values.
public enum SettingsPushCodec {
    public static let maxBytes = 1024
    /// 2100-01-01T00:00:00Z in ms.
    public static let seqMax: Int64 = 4_102_444_800_000
    public static let schema: Int64 = 1
    private static let tag = "Settings"

    /// Push keys in the design key order, which is also the apply order.
    public static let pushKeys = ["halfLen", "etLen", "knockout", "clockDown", "position", "scoreOn", "maxHr"]
    /// Report keys in the design key order.
    public static let reportKeys = ["halfLen", "numPeriods", "etLen", "knockout", "clockDown", "position", "scoreOn", "maxHr"]

    public enum Decoded<T: Equatable & Sendable>: Equatable, Sendable {
        case ok(T)
        /// `rule` is one of the rule names above.
        case rejected(String)
    }

    public static func encodePush(_ p: SettingsPush) -> Data {
        encode("push", "seq", p.seq, pushKeys, p.values)
    }

    public static func encodeReport(_ r: SettingsReport) -> Data {
        encode("report", "appliedSeq", r.appliedSeq, reportKeys, r.values)
    }

    public static func decodePush(_ bytes: Data, _ log: Logger? = nil) -> Decoded<SettingsPush> {
        switch decode(bytes, "push", "seq", pushKeys, requireAll: false, log) {
        case .rejected(let r): return .rejected(r)
        case .ok(let m): return .ok(SettingsPush(m.seq, m.values))
        }
    }

    public static func decodeReport(_ bytes: Data, _ log: Logger? = nil) -> Decoded<SettingsReport> {
        switch decode(bytes, "report", "appliedSeq", reportKeys, requireAll: true, log) {
        case .rejected(let r): return .rejected(r)
        case .ok(let m): return .ok(SettingsReport(m.seq, m.values))
        }
    }

    // MARK: Encoding

    private static func encode(_ kind: String, _ seqKey: String, _ seq: Int64, _ keys: [String], _ values: [String: Stored?]) -> Data {
        var v: [(String, JSONValue)] = []
        for k in keys {
            guard let x = values[k] else { continue }
            v.append((k, scalar(x)))
        }
        let o = JSONValue.object([
            ("schema", .number(JSONNumber(literal: String(schema)))),
            ("kind", .string(kind)),
            (seqKey, .number(JSONNumber(literal: String(seq)))),
            ("values", .object(v)),
        ])
        return Data(o.serialized().utf8)
    }

    private static func scalar(_ x: Stored?) -> JSONValue {
        guard let x else { return .null }
        switch x {
        case .int(let n): return .number(JSONNumber(literal: String(n)))
        case .long(let n): return .number(JSONNumber(literal: String(n)))
        case .bool(let b): return .bool(b)
        // Swift's shortest round-trip text ("40.5", "100.0", "1e+20"); always has "." or "e",
        // so it decodes back to `.double`.
        case .double(let d): return .number(JSONNumber(literal: d.isFinite ? "\(d)" : "null"))
        case .text(let s): return .string(s)
        }
    }

    // MARK: Decoding

    private struct Raw: Equatable, Sendable {
        var seq: Int64
        var values: [String: Stored?]
    }

    private static func decode(
        _ bytes: Data, _ kind: String, _ seqKey: String, _ keys: [String], requireAll: Bool, _ log: Logger?
    ) -> Decoded<Raw> {
        if bytes.count > maxBytes { return .rejected("size") }
        if !isStrictUtf8(bytes) { return .rejected("utf8") }
        guard let root = try? JSONValue.parse(bytes), root.objectValue != nil else { return .rejected("json") }
        if intLiteral(root["schema"]) != schema { return .rejected("schema") }
        guard let k = root["kind"]?.stringValue, k == kind else { return .rejected("kind") }
        guard let seq = intLiteral(root[seqKey]), seq >= 0, seq <= seqMax else { return .rejected(seqKey) }
        guard let vo = root["values"], vo.objectValue != nil else { return .rejected("values") }
        var out: [String: Stored?] = [:]
        // `keys` lists each key once in document order; the subscript takes the last duplicate.
        for key in vo.keys {
            if !keys.contains(key) {
                log?.d(tag, "\(kind) key ignored: \(key)")
                continue
            }
            guard let el = vo[key], let v = rawValue(el) else { return .rejected("values") }
            out[key] = .some(v)
        }
        if requireAll && keys.contains(where: { out[$0] == nil }) { return .rejected("values") }
        return .ok(Raw(seq: seq, values: out))
    }

    /// The scalar as a settings value (`.some(nil)` for JSON null), or nil for an object or array.
    private static func rawValue(_ el: JSONValue) -> Stored?? {
        switch el {
        case .null: return .some(nil)
        case .bool(let b): return .some(.bool(b))
        case .string(let s): return .some(.text(s))
        case .number(let n): return .some(numberValue(n.literal))
        case .array, .object: return nil
        }
    }
}

/// An integer literal (no fraction or exponent) as `.int`, or `.long` beyond 32 bits; other
/// numbers (and integers beyond 64 bits) as `.double`.
fileprivate func numberValue(_ literal: String) -> Stored {
    if !literal.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }), let l = Int64(literal) {
        return Stored.integer(l)
    }
    return .double(Double(literal) ?? .nan)
}

/// A JSON number written without fraction or exponent that fits an Int64, else nil.
fileprivate func intLiteral(_ el: JSONValue?) -> Int64? {
    guard let n = el?.numberValue else { return nil }
    return n.int64
}

/// Strict UTF-8 (overlong forms, surrogates and truncated sequences are errors).
fileprivate func isStrictUtf8(_ bytes: Data) -> Bool {
    var it = bytes.makeIterator()
    var dec = UTF8()
    while true {
        switch dec.decode(&it) {
        case .scalarValue: continue
        case .emptyInput: return true
        case .error: return false
        }
    }
}
