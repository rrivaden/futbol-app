import Foundation

/// A JSON number that keeps its literal text, so `1` and `1.0` stay distinct.
struct JSONNumber: Equatable, Sendable {
    let literal: String

    /// True when the literal has no fraction and no exponent.
    var isIntegerLiteral: Bool { !literal.contains(where: { $0 == "." || $0 == "e" || $0 == "E" }) }

    var double: Double? {
        guard let d = Double(literal), d.isFinite else { return nil }
        return d
    }

    /// The value as Int64 when the literal is an integer literal that fits.
    var int64: Int64? { isIntegerLiteral ? Int64(literal) : nil }

    /// The value as Int64 when it is integral (JSON Schema "integer": `1.0` counts) and fits.
    var integral: Int64? {
        if let i = int64 { return i }
        guard let d = double, d == d.rounded(), abs(d) < 9.0e18 else { return nil }
        return Int64(d)
    }
}

/// A strict RFC 8259 JSON value. Object keys keep their order; with a duplicate key the last
/// one wins on lookup, as in common parsers.
enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(JSONNumber)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    static func == (a: JSONValue, b: JSONValue) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.number(x), .number(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.array(x), .array(y)): return x == y
        case let (.object(x), .object(y)):
            return x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: return false
        }
    }

    /// The member `key` of an object (the last one with a duplicate key); nil when absent or not an object.
    subscript(key: String) -> JSONValue? {
        guard case .object(let members) = self else { return nil }
        return members.last(where: { $0.0 == key })?.1
    }

    var isNull: Bool { if case .null = self { return true } else { return false } }

    var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }

    var boolValue: Bool? { if case .bool(let b) = self { return b } else { return nil } }

    var numberValue: JSONNumber? { if case .number(let n) = self { return n } else { return nil } }

    var arrayValue: [JSONValue]? { if case .array(let a) = self { return a } else { return nil } }

    var objectValue: [(String, JSONValue)]? { if case .object(let o) = self { return o } else { return nil } }

    /// Object keys in document order, each once.
    var keys: [String] {
        guard let o = objectValue else { return [] }
        var seen = Set<String>()
        return o.map(\.0).filter { seen.insert($0).inserted }
    }

    // MARK: Parsing

    struct ParseError: Error, Equatable, CustomStringConvertible {
        /// JSON pointer of the value being parsed when the error occurred.
        var pointer: String
        /// Byte offset in the input.
        var offset: Int
        var msg: String
        var description: String { "\(pointer.isEmpty ? "/" : pointer) at byte \(offset): \(msg)" }
    }

    /// Parses UTF-8 bytes; invalid UTF-8 and trailing data are errors.
    static func parse(_ data: Data) throws -> JSONValue {
        guard String(data: data, encoding: .utf8) != nil else {
            throw ParseError(pointer: "", offset: 0, msg: "invalid UTF-8")
        }
        var p = Parser(bytes: [UInt8](data))
        p.skipWs()
        let v = try p.value("")
        p.skipWs()
        if p.i != p.bytes.count { throw ParseError(pointer: "", offset: p.i, msg: "trailing data") }
        return v
    }

    static func parse(_ text: String) throws -> JSONValue { try parse(Data(text.utf8)) }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0
        var depth = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        mutating func skipWs() {
            while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        }

        func fail(_ ptr: String, _ msg: String) -> ParseError { ParseError(pointer: ptr, offset: i, msg: msg) }

        mutating func expectWord(_ w: String, _ ptr: String) throws {
            let u = Array(w.utf8)
            if i + u.count <= bytes.count && Array(bytes[i..<(i + u.count)]) == u {
                i += u.count
            } else {
                throw fail(ptr, "invalid literal")
            }
        }

        mutating func value(_ ptr: String) throws -> JSONValue {
            guard i < bytes.count else { throw fail(ptr, "unexpected end") }
            switch bytes[i] {
            case UInt8(ascii: "{"): return try object(ptr)
            case UInt8(ascii: "["): return try array(ptr)
            case UInt8(ascii: "\""): return .string(try string(ptr))
            case UInt8(ascii: "t"): try expectWord("true", ptr); return .bool(true)
            case UInt8(ascii: "f"): try expectWord("false", ptr); return .bool(false)
            case UInt8(ascii: "n"): try expectWord("null", ptr); return .null
            case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .number(try number(ptr))
            default: throw fail(ptr, "unexpected character")
            }
        }

        mutating func object(_ ptr: String) throws -> JSONValue {
            depth += 1
            if depth > 512 { throw fail(ptr, "nesting too deep") }
            defer { depth -= 1 }
            i += 1
            var members: [(String, JSONValue)] = []
            skipWs()
            if i < bytes.count && bytes[i] == UInt8(ascii: "}") {
                i += 1
                return .object(members)
            }
            while true {
                skipWs()
                guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw fail(ptr, "expected a key") }
                let k = try string(ptr)
                skipWs()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw fail(ptr, "expected ':'") }
                i += 1
                skipWs()
                let v = try value(ptr + "/" + escapePointer(k))
                members.append((k, v))
                skipWs()
                guard i < bytes.count else { throw fail(ptr, "unexpected end") }
                if bytes[i] == UInt8(ascii: ",") {
                    i += 1
                    continue
                }
                if bytes[i] == UInt8(ascii: "}") {
                    i += 1
                    return .object(members)
                }
                throw fail(ptr, "expected ',' or '}'")
            }
        }

        mutating func array(_ ptr: String) throws -> JSONValue {
            depth += 1
            if depth > 512 { throw fail(ptr, "nesting too deep") }
            defer { depth -= 1 }
            i += 1
            var items: [JSONValue] = []
            skipWs()
            if i < bytes.count && bytes[i] == UInt8(ascii: "]") {
                i += 1
                return .array(items)
            }
            while true {
                skipWs()
                items.append(try value(ptr + "/\(items.count)"))
                skipWs()
                guard i < bytes.count else { throw fail(ptr, "unexpected end") }
                if bytes[i] == UInt8(ascii: ",") {
                    i += 1
                    continue
                }
                if bytes[i] == UInt8(ascii: "]") {
                    i += 1
                    return .array(items)
                }
                throw fail(ptr, "expected ',' or ']'")
            }
        }

        mutating func hex4(_ ptr: String) throws -> UInt32 {
            guard i + 4 <= bytes.count else { throw fail(ptr, "short \\u escape") }
            var v: UInt32 = 0
            for _ in 0..<4 {
                let c = bytes[i]
                let d: UInt32
                switch c {
                case UInt8(ascii: "0")...UInt8(ascii: "9"): d = UInt32(c - UInt8(ascii: "0"))
                case UInt8(ascii: "a")...UInt8(ascii: "f"): d = UInt32(c - UInt8(ascii: "a") + 10)
                case UInt8(ascii: "A")...UInt8(ascii: "F"): d = UInt32(c - UInt8(ascii: "A") + 10)
                default: throw fail(ptr, "bad \\u escape")
                }
                v = v * 16 + d
                i += 1
            }
            return v
        }

        mutating func string(_ ptr: String) throws -> String {
            i += 1
            var out: [UInt8] = []
            while true {
                guard i < bytes.count else { throw fail(ptr, "unterminated string") }
                let c = bytes[i]
                if c == UInt8(ascii: "\"") {
                    i += 1
                    break
                }
                if c < 0x20 { throw fail(ptr, "control character in string") }
                if c != UInt8(ascii: "\\") {
                    out.append(c)
                    i += 1
                    continue
                }
                i += 1
                guard i < bytes.count else { throw fail(ptr, "unterminated escape") }
                let e = bytes[i]
                i += 1
                switch e {
                case UInt8(ascii: "\""): out.append(0x22)
                case UInt8(ascii: "\\"): out.append(0x5C)
                case UInt8(ascii: "/"): out.append(0x2F)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"):
                    var cp = try hex4(ptr)
                    if cp >= 0xD800 && cp <= 0xDBFF {
                        guard i + 1 < bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") else {
                            throw fail(ptr, "lone high surrogate")
                        }
                        i += 2
                        let lo = try hex4(ptr)
                        guard lo >= 0xDC00 && lo <= 0xDFFF else { throw fail(ptr, "bad low surrogate") }
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                    } else if cp >= 0xDC00 && cp <= 0xDFFF {
                        throw fail(ptr, "lone low surrogate")
                    }
                    guard let scalar = Unicode.Scalar(cp) else { throw fail(ptr, "bad code point") }
                    out.append(contentsOf: Array(String(Character(scalar)).utf8))
                default:
                    throw fail(ptr, "bad escape")
                }
            }
            return String(decoding: out, as: UTF8.self)
        }

        mutating func number(_ ptr: String) throws -> JSONNumber {
            let start = i
            func isDigit(_ c: UInt8) -> Bool { c >= UInt8(ascii: "0") && c <= UInt8(ascii: "9") }
            if bytes[i] == UInt8(ascii: "-") { i += 1 }
            guard i < bytes.count, isDigit(bytes[i]) else { throw fail(ptr, "bad number") }
            if bytes[i] == UInt8(ascii: "0") {
                i += 1
            } else {
                while i < bytes.count, isDigit(bytes[i]) { i += 1 }
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
                i += 1
                guard i < bytes.count, isDigit(bytes[i]) else { throw fail(ptr, "bad fraction") }
                while i < bytes.count, isDigit(bytes[i]) { i += 1 }
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
                i += 1
                if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
                guard i < bytes.count, isDigit(bytes[i]) else { throw fail(ptr, "bad exponent") }
                while i < bytes.count, isDigit(bytes[i]) { i += 1 }
            }
            return JSONNumber(literal: String(decoding: bytes[start..<i], as: UTF8.self))
        }
    }

    // MARK: Writing

    /// Compact JSON text; number literals are written as parsed.
    func serialized() -> String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n.literal
        case .string(let s): return JSONValue.quote(s)
        case .array(let a): return "[" + a.map { $0.serialized() }.joined(separator: ",") + "]"
        case .object(let o): return "{" + o.map { JSONValue.quote($0.0) + ":" + $0.1.serialized() }.joined(separator: ",") + "}"
        }
    }

    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 {
                    out += String(format: "\\u%04x", u.value)
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }
}

/// RFC 6901 escaping of one pointer token.
func escapePointer(_ s: String) -> String {
    s.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
}
