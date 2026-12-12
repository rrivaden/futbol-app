import Foundation
import FutbolCore

/// `KeyValueStore` over `UserDefaults` (design `DefaultsStore` row), keys prefixed `futbol.`.
///
/// Each value is stored as a one-entry dictionary that names its `Stored` case (`["int": 30]`,
/// `["long": 4294967326]`, `["bool": true]`, `["double": 30.0]`, `["text": "30"]`), because a
/// plain `NSNumber` cannot tell `true` from `1` or a 32-bit from a 64-bit value on every
/// platform. A stored value therefore loads as the same case, and the Core turns a wrong case
/// into the default (design "Ports", `Stored`). Anything else under a key (no dictionary, an
/// unknown tag, a value of the wrong type) reads as absent. `set` returns true: `UserDefaults`
/// cannot report a failed write (Requirement 6.2).
final class DefaultsStore: KeyValueStore, @unchecked Sendable {
    static let prefix = "futbol."
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func get(_ key: String) -> Stored? {
        guard let d = defaults.dictionary(forKey: Self.prefix + key), d.count == 1, let (tag, v) = d.first else {
            return nil
        }
        switch tag {
        case "int":
            guard let n = Self.int64(v), n >= Int64(Int32.min), n <= Int64(Int32.max) else { return nil }
            return .int(Int32(n))
        case "long":
            return Self.int64(v).map { .long($0) }
        case "bool":
            return (v as? Bool).map { .bool($0) }
        case "double":
            return Self.double(v).map { .double($0) }
        case "text":
            return (v as? String).map { .text($0) }
        default:
            return nil
        }
    }

    @discardableResult
    func set(_ key: String, _ value: Stored) -> Bool {
        let d: [String: Any]
        switch value {
        case .int(let v): d = ["int": Int64(v)]
        case .long(let v): d = ["long": v]
        case .bool(let v): d = ["bool": v]
        case .double(let v): d = ["double": v]
        case .text(let v): d = ["text": v]
        }
        defaults.set(d, forKey: Self.prefix + key)
        return true
    }

    private static func int64(_ v: Any) -> Int64? {
        if let n = v as? Int64 { return n }
        if let n = v as? Int { return Int64(n) }
        if let n = v as? NSNumber { return n.int64Value }
        return nil
    }

    private static func double(_ v: Any) -> Double? {
        if let n = v as? Double { return n }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }
}
