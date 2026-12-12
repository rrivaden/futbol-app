import Foundation

/// Plain UTF-8 JSON encode and decode of a `MatchRecord` (`docs/match-record.md` "Encoding")
/// with `JSONEncoder` and `JSONDecoder`. Encode omits nil optional keys (route and HR items keep
/// `null` in place). Decode first runs `MatchRecordValidator` (rules 1..41, first failure
/// wins); only a valid record is decoded, with unknown keys ignored.
public enum MatchRecordCodec {
    public enum Decoded: Equatable, Sendable {
        case ok(MatchRecord)
        /// `rule` is the stable rule name of docs/match-record.md.
        case rejected(rule: String)
    }

    public static func encode(_ r: MatchRecord) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoding plain structs of numbers, strings and Booleans cannot fail.
        return (try? enc.encode(r)) ?? Data("{}".utf8)
    }

    public static func encodeToString(_ r: MatchRecord) -> String {
        String(decoding: encode(r), as: UTF8.self)
    }

    public static func decode(_ data: Data) -> Decoded {
        switch MatchRecordValidator.validate(data) {
        case .invalid(let rule):
            return .rejected(rule: rule)
        case .valid:
            do {
                return .ok(try JSONDecoder().decode(MatchRecord.self, from: data))
            } catch {
                // A record that passed rules 1..41 always decodes; this is a Core defect.
                return .rejected(rule: "json")
            }
        }
    }
}
