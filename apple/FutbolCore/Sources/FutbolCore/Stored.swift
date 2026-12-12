import Foundation

/// A `KeyValueStore` value (design "Ports"). Setters take `Stored?` where Garmin takes
/// `Object?`: only `.int` is a Monkey C `Number` and only `.bool` a flag. `.long` exists so a
/// stored 64-bit value loads as the default and is never truncated (4294967326 would be 30).
public enum Stored: Equatable, Sendable {
    case int(Int32)
    case long(Int64)
    case bool(Bool)
    case double(Double)
    case text(String)

    /// `.int` for a value that fits `Int32`, `.long` otherwise.
    public static func integer(_ v: Int64) -> Stored {
        if v >= Int64(Int32.min) && v <= Int64(Int32.max) { return .int(Int32(v)) }
        return .long(v)
    }

    /// The value as an `Int` when this is `.int`, nil otherwise.
    public var intValue: Int? {
        if case .int(let v) = self { return Int(v) }
        return nil
    }

    /// The value when this is `.bool`, nil otherwise.
    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }
}
