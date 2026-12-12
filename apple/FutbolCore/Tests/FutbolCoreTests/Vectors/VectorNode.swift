import Foundation
@testable import FutbolCore

/// A malformed vector: names the file and the JSON pointer of the problem (Requirement 11.6).
struct VectorFormatError: Error, CustomStringConvertible {
    var file: String
    var pointer: String
    var msg: String
    var description: String { "\(file) \(pointer): \(msg)" }
}

/// A strict view of one JSON value at `pointer` in `file`. Every accessor fails with a
/// `VectorFormatError` on a wrong type; `obj(allowed:required:)` checks the key set. The runner
/// does not re-implement the JSON Schema (`scripts/vectors.sh check` is the gate); it checks what
/// it reads, so an unknown or mistyped key never passes silently.
struct VectorNode {
    let file: String
    let pointer: String
    let value: JSONValue

    func fail(_ msg: String) -> VectorFormatError {
        VectorFormatError(file: file, pointer: pointer.isEmpty ? "/" : pointer, msg: msg)
    }

    func child(_ key: String, _ v: JSONValue) -> VectorNode {
        VectorNode(file: file, pointer: pointer + "/" + escapePointer(key), value: v)
    }

    var isNull: Bool { value.isNull }
    var isBool: Bool { value.boolValue != nil }
    var isString: Bool { value.stringValue != nil }
    var isNumber: Bool { value.numberValue != nil }
    var isInteger: Bool { value.numberValue?.isIntegerLiteral ?? false }
    var isObject: Bool { value.objectValue != nil }
    var isArray: Bool { value.arrayValue != nil }

    // MARK: objects

    struct Obj {
        let node: VectorNode
        var keys: [String] { node.value.keys }
        func has(_ k: String) -> Bool { node.value[k] != nil }
        subscript(_ k: String) -> VectorNode {
            get throws {
                guard let v = node.value[k] else { throw node.fail("missing key \"\(k)\"") }
                return node.child(k, v)
            }
        }
        func opt(_ k: String) -> VectorNode? { node.value[k].map { node.child(k, $0) } }
        func entries() -> [(String, VectorNode)] { keys.compactMap { k in node.value[k].map { (k, node.child(k, $0)) } } }
    }

    /// This value as an object whose keys are all in `allowed`; `required` keys must be present.
    func obj(_ allowed: Set<String>, _ required: Set<String> = []) throws -> Obj {
        guard isObject else { throw fail("expected an object, got \(describe())") }
        for k in value.keys where !allowed.contains(k) {
            throw child(k, value[k] ?? .null).fail("unknown key \"\(k)\" (allowed: \(allowed.sorted().joined(separator: ", ")))")
        }
        for k in required.sorted() where value[k] == nil { throw fail("missing key \"\(k)\"") }
        return Obj(node: self)
    }

    /// Any object, keys unchecked (the caller checks them).
    func anyObj() throws -> Obj {
        guard isObject else { throw fail("expected an object, got \(describe())") }
        return Obj(node: self)
    }

    // MARK: arrays

    func arr(nonEmpty: Bool = false) throws -> [VectorNode] {
        guard let a = value.arrayValue else { throw fail("expected an array, got \(describe())") }
        if nonEmpty && a.isEmpty { throw fail("expected a non-empty array") }
        return a.enumerated().map { child(String($0.offset), $0.element) }
    }

    // MARK: scalars

    func str() throws -> String {
        guard let s = value.stringValue else { throw fail("expected a string, got \(describe())") }
        return s
    }

    func bool() throws -> Bool {
        guard let b = value.boolValue else { throw fail("expected a boolean, got \(describe())") }
        return b
    }

    func long() throws -> Int64 {
        guard let n = value.numberValue, n.isIntegerLiteral else { throw fail("expected an integer, got \(describe())") }
        guard let v = n.int64 else { throw fail("integer out of 64-bit range: \(n.literal)") }
        return v
    }

    func int() throws -> Int {
        let v = try long()
        if v < Int64(Int32.min) || v > Int64(Int32.max) { throw fail("integer out of 32-bit range: \(v)") }
        return Int(v)
    }

    func double() throws -> Double {
        guard let n = value.numberValue else { throw fail("expected a number, got \(describe())") }
        guard let d = n.double else { throw fail("not a number: \(n.literal)") }
        return d
    }

    func intOrNull() throws -> Int? { isNull ? nil : try int() }
    func longOrNull() throws -> Int64? { isNull ? nil : try long() }
    func doubleOrNull() throws -> Double? { isNull ? nil : try double() }
    func strOrNull() throws -> String? { isNull ? nil : try str() }

    /// One of `names`.
    func enumName<C: Collection>(_ names: C) throws -> String where C.Element == String {
        let s = try str()
        if !names.contains(s) { throw fail("\"\(s)\" is not one of \(names.joined(separator: ", "))") }
        return s
    }

    /// A stored value: integer (`.int`, or `.long` beyond 32 bits), Boolean, string,
    /// `{"float": x}` (`.double`); `null` is absent.
    func stored() throws -> Stored? {
        if isNull { return nil }
        if let b = value.boolValue { return .bool(b) }
        if let s = value.stringValue { return .text(s) }
        if isInteger { return Stored.integer(try long()) }
        if isObject { return .double(try obj(["float"], ["float"])["float"].double()) }
        throw fail("a stored value is an integer, boolean, string, { \"float\": x } or null; got \(describe())")
    }

    func describe() -> String {
        switch value {
        case .null: return "null"
        case .object: return "an object"
        case .array: return "an array"
        case .string(let s): return "string \(JSONValue.quote(s))"
        case .bool(let b): return "boolean \(b)"
        case .number(let n): return "number \(n.literal)"
        }
    }
}

/// Collects mismatches of one case or step as `<where> <what>: expected X got Y`.
final class Check {
    let place: String
    private(set) var out: [String]

    init(_ place: String) {
        self.place = place
        out = []
    }

    func add(_ line: String) { out.append(line) }

    func eq<T: Equatable>(_ what: String, _ want: T?, _ got: T?) {
        if want != got { out.append("\(place) \(what): expected \(show(want)) got \(show(got))") }
    }

    func near(_ what: String, _ want: Double?, _ got: Double?, _ tol: Double) {
        guard let w = want, let g = got else { return eq(what, want, got) }
        if abs(w - g) > tol { out.append("\(place) \(what): expected \(w) got \(g) (tolerance \(tol))") }
    }

    func show<T>(_ v: T?) -> String {
        guard let v else { return "null" }
        if let s = v as? String { return "\"\(s)\"" }
        return "\(v)"
    }
}
