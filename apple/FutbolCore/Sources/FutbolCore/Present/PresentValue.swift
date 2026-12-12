import Foundation

/// A presenter field value as the `present` vectors compare it (`shared/vectors/README.md`):
/// texts, integers, decimals, Booleans, enum vector names, lists, objects with an optional
/// variant name (`type`), and nil.
public indirect enum PresentValue: Equatable, Sendable {
    case text(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    /// An enum's vector name (`OK`, `ZONE_3`, `END_HALF`, ...).
    case name(String)
    case list([PresentValue])
    /// A nested value; `type` is the variant name (`TotalsPage`, `Scoreboard`, ...) or nil.
    case object(type: String?, fields: [String: PresentValue])
    case null

    public static func of(_ s: String?) -> PresentValue { s.map { .text($0) } ?? .null }
    public static func of(_ v: Int?) -> PresentValue { v.map { .int(Int64($0)) } ?? .null }
    public static func of(_ v: Int64?) -> PresentValue { v.map { .int($0) } ?? .null }
    public static func of(_ v: Double?) -> PresentValue { v.map { .double($0) } ?? .null }
    public static func of(_ v: Bool?) -> PresentValue { v.map { .bool($0) } ?? .null }
}

/// A presenter model or value whose fields the `present` vectors compare.
public protocol PresentFields {
    func presentFields() -> [String: PresentValue]
}
